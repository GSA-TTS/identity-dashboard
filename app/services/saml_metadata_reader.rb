# frozen_string_literal: true

# Reads the SAML metadata file of a partner's app, to fill in the guided setup.
#
# The file is untrusted. It is limited in size, a document type is refused (so no entity is ever
# defined), and the parser never uses the network. Nothing here follows an address in the file.
#
# `SamlIdp::IncomingMetadata` reads part of the same file, but it skips the entity ID, keys with no
# stated use and any certificate after the first. It also takes `isDefault="false"` as true.
class SamlMetadataReader
  # The file can't be used at all. The message is ready to show to the person.
  class Error < StandardError
    def initialize(key, **)
      super(I18n.t("saml_metadata.errors.#{key}", **))
    end
  end

  # @!attribute pem [String]
  # @!attribute use [String] signing, encryption, both or unstated
  # @!attribute selected [Boolean] whether we suggest adding it to the configuration
  Certificate = Struct.new(:pem, :use, :selected, keyword_init: true)

  Result = Struct.new(
    :issuer, :acs_url, :assertion_consumer_logout_service_url, :block_encryption,
    :certificates, :notes,
    keyword_init: true
  )

  MAX_BYTES = 256.kilobytes
  MAX_LISTED = 5

  NAMESPACES = {
    'md' => 'urn:oasis:names:tc:SAML:2.0:metadata',
    'ds' => 'http://www.w3.org/2000/09/xmldsig#',
  }.freeze
  POST_BINDING = 'urn:oasis:names:tc:SAML:2.0:bindings:HTTP-POST'

  # Login.gov's names for the algorithms it can encrypt with, best first
  BLOCK_ENCRYPTIONS = {
    'http://www.w3.org/2009/xmlenc11#aes256-gcm' => 'aes256-gcm',
    'http://www.w3.org/2001/04/xmlenc#aes256-cbc' => 'aes256-cbc',
  }.freeze
  # EncryptionMethod also lists how the key is sent, such as rsa-oaep. Those aren't a choice here.
  BLOCK_ENCRYPTION_PATTERN = /#(aes\d+|tripledes)-(cbc|gcm)\z/

  # @param [String] xml
  def initialize(xml)
    @xml = xml.to_s
    @notes = []
  end

  # @return [Result]
  # @raise [Error]
  def read
    raise Error, :blank if @xml.empty?
    raise Error.new(:too_large, limit: MAX_BYTES / 1.kilobyte) if @xml.bytesize > MAX_BYTES

    Result.new(
      issuer:,
      acs_url:,
      assertion_consumer_logout_service_url:,
      block_encryption:,
      certificates:,
      notes: @notes,
    )
  end

  private

  def note(key, **)
    @notes << I18n.t("saml_metadata.notes.#{key}", **)
  end

  def document
    @document ||= begin
      parsed = Nokogiri::XML::Document.parse(@xml) { |config| config.strict.nonet }
      raise Error, :doctype if parsed.internal_subset

      parsed
    rescue Nokogiri::XML::SyntaxError, EncodingError, ArgumentError
      raise Error, :invalid_xml
    end
  end

  def descriptor
    @descriptor ||= begin
      found = document.xpath('//md:EntityDescriptor/md:SPSSODescriptor', NAMESPACES)
      raise Error, missing_descriptor_error if found.empty?

      note(:several_apps) if found.map(&:parent).uniq.size > 1
      found.first
    end
  end

  def missing_descriptor_error
    return :identity_provider if document.at_xpath('//md:IDPSSODescriptor', NAMESPACES)

    :not_metadata
  end

  def issuer
    entity_id = descriptor.parent['entityID'].to_s.strip
    note(:issuer_missing) if entity_id.blank?
    entity_id.presence
  end

  def acs_url
    services = descriptor.xpath('md:AssertionConsumerService', NAMESPACES)
    usable, unusable = services.partition { |el| post?(el) && web_address?(el['Location']) }
    chosen = default_service(usable)
    others = (usable - [chosen]).pluck('Location').uniq - [chosen&.[]('Location')]

    note(:acs_missing) if chosen.nil?
    note(:acs_others, addresses: list(others)) if others.any?
    note(:acs_unusable, addresses: list(unusable.pluck('Location'))) if unusable.any?
    chosen && chosen['Location'].strip
  end

  # The order in section 2.2.3 of the SAML metadata specification
  def default_service(services)
    services.find { |el| el['isDefault'].to_s.match?(/\A(true|1)\z/) } ||
      services.find { |el| el['isDefault'].nil? } ||
      services.first
  end

  # Login.gov sends its answer to a logout request here, so a ResponseLocation comes first.
  def assertion_consumer_logout_service_url
    services = descriptor.xpath('md:SingleLogoutService', NAMESPACES)
    addresses = services.select { |el| post?(el) }
      .map { |el| (el['ResponseLocation'].presence || el['Location']).to_s.strip }
      .select { |address| web_address?(address) }
      .uniq

    if addresses.empty?
      note(services.empty? ? :logout_missing : :logout_unusable)
    elsif addresses.many?
      note(:logout_others, addresses: list(addresses.drop(1)))
    end
    addresses.first
  end

  def post?(element)
    element['Binding'] == POST_BINDING
  end

  def web_address?(address)
    URI.parse(address.to_s.strip).is_a?(URI::HTTP)
  rescue URI::InvalidURIError
    false
  end

  def block_encryption
    methods = descriptor.xpath(
      "md:KeyDescriptor[not(@use='signing')]/md:EncryptionMethod/@Algorithm", NAMESPACES
    ).map(&:value)
    ciphers = methods.grep(BLOCK_ENCRYPTION_PATTERN)
    supported = BLOCK_ENCRYPTIONS.find { |algorithm, _name| ciphers.include?(algorithm) }&.last

    if supported.nil?
      note(:encryption_unsupported, methods: list(ciphers.map { |c| c.split('#').last })) if
        ciphers.any?
      note(:encryption_missing) if ciphers.empty?
    end
    supported
  end

  # Each certificate we can read, with every use stated for it
  def certificate_uses
    descriptor.xpath('md:KeyDescriptor', NAMESPACES).each_with_object({}) do |key, uses|
      key.xpath('ds:KeyInfo/ds:X509Data', NAMESPACES).each do |x509_data|
        read_pems(x509_data).each do |pem|
          (uses[pem] ||= []) << (key['use'].presence || 'unstated')
        end
      end
    end
  end

  def read_pems(x509_data)
    certificates = x509_data.xpath('ds:X509Certificate', NAMESPACES)
      .filter_map { |el| parse_certificate(el.text) }
    leaves = certificates.reject do |cert|
      certificates.any? { |other| other != cert && other.issuer == cert.subject }
    end
    # Two certificates that name each other would leave none
    leaves = certificates if leaves.empty?
    note(:certificate_chain) if leaves.size < certificates.size
    leaves.map(&:to_pem)
  end

  def parse_certificate(text)
    OpenSSL::X509::Certificate.new(Base64.decode64(text.gsub(/-----[A-Z ]+-----/, '')))
  rescue OpenSSL::X509::CertificateError
    note(:certificate_unreadable)
    nil
  end

  def certificates
    without_certificate = 'md:KeyDescriptor[not(.//ds:X509Certificate)]'
    note(:key_without_certificate) if descriptor.at_xpath(without_certificate, NAMESPACES)
    uses = certificate_uses
    note(:certificate_missing) if uses.empty?

    # Login.gov checks requests and encrypts answers with the same certificate
    signs, encrypts_only = uses.keys.partition { |pem| uses[pem] != ['encryption'] }
    note(:separate_certificates) if signs.any? && encrypts_only.any?
    suggested = signs.presence || encrypts_only

    uses.map do |pem, stated|
      Certificate.new(pem:, use: summarize(stated), selected: suggest?(pem, suggested))
    end
  end

  def suggest?(pem, suggested)
    return false unless suggested.include?(pem)
    return true if OpenSSL::X509::Certificate.new(pem).not_after.future?

    note(:certificate_expired)
    false
  end

  def summarize(uses)
    return 'both' if (%w[signing encryption] - uses).empty?

    (uses - ['unstated']).first || 'unstated'
  end

  def list(items)
    items = items.map { |item| item.to_s.truncate(200) }
    return items.join(', ') if items.size <= MAX_LISTED

    I18n.t(
      'saml_metadata.notes.list_with_more',
      items: items.first(MAX_LISTED).join(', '),
      count: items.size - MAX_LISTED,
    )
  end
end
