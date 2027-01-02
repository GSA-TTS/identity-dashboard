# frozen_string_literal: true

# What we read from a SAML metadata file, as shown to the person for correction. Saving it fills in
# the steps of their guided setup. It doesn't create or change an app.
class SamlMetadataImport
  include ActiveModel::Model

  FIELDS = %i[issuer acs_url assertion_consumer_logout_service_url block_encryption].freeze
  REDIRECT_FIELDS = (FIELDS - [:issuer]).freeze

  attr_accessor :user, :fingerprints, *FIELDS
  attr_reader :encoded_metadata

  delegate :notes, :certificates, to: :result

  validates :block_encryption, inclusion: { in: ServiceProvider.block_encryptions.keys }
  validate :steps_accept_values

  # @param [String] text Pasted text. The browser already turned it into UTF-8, so the encoding in
  #   the XML declaration may be wrong, and space before the declaration would be an error.
  def self.from_text(text, user:)
    new(user:, metadata: text.to_s.sub(/\A\s*(<\?xml[^>]*\?>)?\s*/, '')).fill_in
  end

  # @param [#read] file
  def self.from_file(file, user:)
    # One byte past the limit is enough for the reader to refuse the file
    new(user:, metadata: file.read(SamlMetadataReader::MAX_BYTES + 1).to_s).fill_in
  end

  def self.fingerprint(pem)
    OpenSSL::Digest::SHA256.hexdigest(OpenSSL::X509::Certificate.new(pem).to_der)
  rescue OpenSSL::X509::CertificateError
    nil
  end

  def metadata=(text)
    @encoded_metadata = Base64.strict_encode64(text)
  end

  # The review page sends the file back, so that the page can be shown again when there's an error
  def encoded_metadata=(value)
    @encoded_metadata = value.to_s
  end

  # Takes each value from the file, or from the person's earlier answers if the file has none
  # @raise [SamlMetadataReader::Error]
  def fill_in
    FIELDS.each do |field|
      public_send("#{field}=", result[field] || step_for(field).public_send(field))
    end
    self.fingerprints = certificates.select(&:selected).map { |c| self.class.fingerprint(c.pem) }
    self
  end

  # @raise [SamlMetadataReader::Error]
  def result
    @result ||= SamlMetadataReader.new(Base64.decode64(encoded_metadata.to_s)).read
  end

  def save
    return false unless valid?

    WizardStep.transaction { steps.each_value(&:save!) }
    true
  end

  private

  def steps
    @steps ||= %w[issuer logo_and_cert redirects].index_with do |step_name|
      WizardStepPolicy::Scope.new(user, WizardStep).resolve
        .find_or_initialize_by(step_name:, user:)
        .tap { |step| step.current_user_id = user.id }
    end
  end

  def step_for(field)
    steps[WizardStep::ATTRIBUTE_STEP_LOOKUP[field.to_s]]
  end

  def steps_accept_values
    fill_in_steps
    # Every value can be left for later. The step itself asks for what it requires.
    copy_errors('issuer', [:issuer]) if issuer.present?
    copy_errors('redirects', REDIRECT_FIELDS)
  end

  def fill_in_steps
    {
      'issuer' => { 'issuer' => issuer.to_s.strip },
      'redirects' => REDIRECT_FIELDS.to_h { |field| [field.to_s, public_send(field).to_s.strip] },
      'logo_and_cert' => { 'certs' => chosen_certs },
    }.each do |step_name, values|
      step = steps[step_name]
      step.wizard_form_data = step.wizard_form_data.merge(values)
    end
  end

  # Certificates added some other way stay. Ones from this file are there only if they're chosen.
  def chosen_certs
    from_file = certificates.index_by { |certificate| self.class.fingerprint(certificate.pem) }
    kept = steps['logo_and_cert'].certs.reject { |pem| from_file.key?(self.class.fingerprint(pem)) }
    kept + from_file.slice(*Array(fingerprints)).values.map(&:pem)
  end

  def copy_errors(step_name, fields)
    step = steps[step_name]
    step.valid?
    fields.each do |field|
      step.errors[field].each { |message| errors.add(field, message) }
    end
  end
end
