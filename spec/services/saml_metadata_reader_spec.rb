require 'rails_helper'

describe SamlMetadataReader do
  subject(:result) { described_class.new(xml).read }

  let(:pem) { build_pem(serial: 11) }
  let(:other_pem) { build_pem(serial: 22) }
  let(:acs) { acs_xml('https://permits.example.gov/acs') }
  let(:logout) { logout_xml('https://permits.example.gov/logout') }
  let(:key) { key_xml(pem, methods: [SamlMetadataHelpers::GCM]) }
  let(:body) { [key, logout, acs] }
  let(:xml) { metadata_xml(body) }

  def note(key, **) = I18n.t("saml_metadata.notes.#{key}", **)
  def error(key, **) = I18n.t("saml_metadata.errors.#{key}", **)

  it 'reads a complete file without notes' do
    expect(result).to have_attributes(
      issuer: 'urn:example:city:permits',
      acs_url: 'https://permits.example.gov/acs',
      assertion_consumer_logout_service_url: 'https://permits.example.gov/logout',
      block_encryption: 'aes256-gcm',
      notes: [],
    )
    expect(result.certificates.map(&:to_h)).to eq([{ pem:, use: 'unstated', selected: true }])
  end

  it 'reads a UTF-16 file' do
    prolog = '<?xml version="1.0" encoding="UTF-16"?>'
    utf16 = "\uFEFF#{metadata_xml(body, prolog:)}".encode('UTF-16LE').b

    expect(described_class.new(utf16).read.issuer).to eq('urn:example:city:permits')
  end

  it 'reads the bytes of an uploaded file as UTF-8' do
    xml = metadata_xml(body, entity_id: 'urn:example:cañon').b

    expect(described_class.new(xml).read.issuer).to eq('urn:example:cañon')
  end

  it 'says what is missing' do
    result = described_class.new(metadata_xml('', entity_id: ' ')).read

    expect(result.to_h.except(:notes).values).to eq([nil, nil, nil, nil, []])
    expect(result.notes).to contain_exactly(
      note(:issuer_missing), note(:acs_missing), note(:logout_missing),
      note(:encryption_missing), note(:certificate_missing)
    )
  end

  describe 'sign-in response addresses' do
    def read_acs(*services) = described_class.new(metadata_xml([key, logout, *services])).read

    it 'takes the default one and lists the others' do
      result = read_acs(
        acs_xml('https://a.example.gov/acs', index: 0),
        acs_xml('https://b.example.gov/acs', index: 1, default: true),
      )

      expect(result.acs_url).to eq('https://b.example.gov/acs')
      expect(result.notes).to eq([note(:acs_others, addresses: 'https://a.example.gov/acs')])
    end

    it 'does not take one marked as not the default' do
      result = read_acs(
        acs_xml('https://a.example.gov/acs', default: false),
        acs_xml('https://b.example.gov/acs'),
      )

      expect(result.acs_url).to eq('https://b.example.gov/acs')
    end

    it 'leaves out other bindings and addresses that are not web addresses' do
      result = read_acs(
        acs_xml('https://a.example.gov/art', binding: 'urn:oasis:names:tc:SAML:2.0:bindings:PAOS'),
        acs_xml('javascript:alert(1)'),
      )

      expect(result.acs_url).to be_nil
      expect(result.notes).to eq(
        [
          note(:acs_missing),
          note(:acs_unusable, addresses: 'https://a.example.gov/art, javascript:alert(1)'),
        ],
      )
    end

    it 'shortens a long list' do
      result = read_acs(Array.new(9) { |i| acs_xml("https://#{i}.example.gov/acs") })

      expect(result.notes.sole).to end_with('https://5.example.gov/acs and 3 more')
    end
  end

  describe 'logout address' do
    def read_logout(*services) = described_class.new(metadata_xml([key, acs, *services])).read

    it 'prefers the address for responses' do
      result = read_logout(
        logout_xml('https://a.example.gov/slo', response: 'https://a.example.gov/slo-response'),
      )

      expect(result.assertion_consumer_logout_service_url).to eq('https://a.example.gov/slo-response')
    end

    it 'says when there is one that cannot be used' do
      result = read_logout(
        logout_xml('https://a.example.gov/slo', binding: SamlMetadataHelpers::REDIRECT_BINDING),
      )

      expect(result.assertion_consumer_logout_service_url).to be_nil
      expect(result.notes).to eq([note(:logout_unusable)])
    end

    it 'lists the ones not used' do
      result = read_logout(logout_xml('https://a.example.gov'), logout_xml('https://b.example.gov'))

      expect(result.notes).to eq([note(:logout_others, addresses: 'https://b.example.gov')])
    end
  end

  describe 'encryption' do
    def read_methods(*methods, use: nil)
      described_class.new(metadata_xml([key_xml(pem, use:, methods:), logout, acs])).read
    end

    it 'takes the best one both sides support' do
      result = read_methods(SamlMetadataHelpers::CBC, SamlMetadataHelpers::GCM)

      expect(result.block_encryption).to eq('aes256-gcm')
    end

    it 'says when none is supported, and ignores key transport methods' do
      result = read_methods(
        'http://www.w3.org/2001/04/xmlenc#aes128-cbc',
        'http://www.w3.org/2001/04/xmlenc#rsa-oaep-mgf1p',
      )

      expect(result.block_encryption).to be_nil
      expect(result.notes).to eq([note(:encryption_unsupported, methods: 'aes128-cbc')])
    end
  end

  describe 'certificates' do
    def read_keys(*keys) = described_class.new(metadata_xml([*keys, logout, acs])).read

    def notes(result) = result.notes - [note(:encryption_missing)]

    it 'reads every certificate, not only the first' do
      result = read_keys(key_xml(pem, use: 'signing'), key_xml(other_pem, use: 'signing'))

      expect(result.certificates.map(&:pem)).to eq([pem, other_pem])
      expect(result.certificates).to all(have_attributes(use: 'signing', selected: true))
      expect(notes(result)).to be_empty
    end

    it 'lists one certificate once when it is given for both uses' do
      result = read_keys(key_xml(pem, use: 'signing'), key_xml(pem, use: 'encryption'))

      expect(result.certificates.sole).to have_attributes(use: 'both', selected: true)
      expect(notes(result)).to be_empty
    end

    it 'selects the signing one and says so when encryption has its own' do
      result = read_keys(key_xml(pem, use: 'signing'), key_xml(other_pem, use: 'encryption'))

      expect(result.certificates.map(&:selected)).to eq([true, false])
      expect(notes(result)).to eq([note(:separate_certificates)])
    end

    it 'does not select an expired one' do
      pem
      result = travel_to(2.years.from_now) { read_keys(key_xml(pem)) }

      expect(result.certificates.sole.selected).to be(false)
      expect(notes(result)).to eq([note(:certificate_expired)])
    end

    it 'leaves out the certificates that issued the one of the app' do
      root = OpenSSL::X509::Certificate.new(pem)
      root.subject = root.issuer
      root.sign(OpenSSL::PKey::RSA.new(2048), OpenSSL::Digest.new('SHA256'))
      result = read_keys(key_xml(root.to_pem, pem))

      expect(result.certificates.map(&:pem)).to eq([pem])
      expect(notes(result)).to eq([note(:certificate_chain)])
    end

    it 'says when a certificate cannot be read' do
      result = read_keys(key_xml('bm90IGEgY2VydA=='))

      expect(result.certificates).to be_empty
      expect(notes(result)).to eq([note(:certificate_unreadable), note(:certificate_missing)])
    end

    it 'says when a key has no certificate' do
      result = read_keys(key_xml(pem), key_xml(use: 'encryption'))

      expect(result.certificates.sole.pem).to eq(pem)
      expect(notes(result)).to eq([note(:key_without_certificate)])
    end
  end

  it 'reads the first of several apps and says so' do
    one = metadata_xml(body, prolog: '', entity_id: 'one')
    two = metadata_xml(body, prolog: '', entity_id: 'two')
    result = described_class.new(
      "<EntitiesDescriptor xmlns='urn:oasis:names:tc:SAML:2.0:metadata'>#{one}#{two}" \
      '</EntitiesDescriptor>',
    ).read

    expect(result.issuer).to eq('one')
    expect(result.notes).to eq([note(:several_apps)])
  end

  describe 'files that are refused' do
    def expect_error(xml, message)
      expect { described_class.new(xml).read }.to raise_error(described_class::Error, message)
    end

    it 'refuses an empty file' do
      expect_error('', error(:blank))
    end

    it 'refuses a file over the limit before parsing it' do
      expect(Nokogiri::XML::Document).to_not receive(:parse)

      expect_error(xml + (' ' * described_class::MAX_BYTES), error(:too_large, limit: 256))
    end

    it 'refuses an external entity without reading it' do
      Tempfile.create('secret') do |file|
        file.write('do-not-read')
        file.flush
        prolog = "<?xml version='1.0'?><!DOCTYPE x [<!ENTITY e SYSTEM 'file://#{file.path}'>]>"

        expect_error(metadata_xml(body, prolog:, entity_id: 'a').sub('<ds:X509Data>', '&e;\0'),
                     error(:doctype))
      end
    end

    it 'refuses a remote document type without fetching it' do
      request = stub_request(:any, /evil.example.com/)
      prolog = '<!DOCTYPE x SYSTEM "http://evil.example.com/x.dtd">'

      expect_error(metadata_xml(body, prolog:), error(:doctype))
      expect(request).to_not have_been_made
    end

    it 'refuses entities that expand to a large text' do
      entities = ('b'..'i').map { |c| "<!ENTITY #{c} '#{"&#{c.ord.pred.chr};" * 10}'>" }.join
      prolog = "<!DOCTYPE x [<!ENTITY a 'aaaaaaaaaa'>#{entities}]>"

      expect { described_class.new(metadata_xml(body, prolog:, entity_id: '&i;')).read }
        .to raise_error(described_class::Error)
    end

    it 'refuses broken XML, other XML and identity provider metadata' do
      expect_error(xml.sub('</SPSSODescriptor>', ''), error(:invalid_xml))
      expect_error('plain text', error(:invalid_xml))
      expect_error('<html/>', error(:not_metadata))
      expect_error(xml.gsub('SPSSODescriptor', 'IDPSSODescriptor'), error(:identity_provider))
    end
  end
end
