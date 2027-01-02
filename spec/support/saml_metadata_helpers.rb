# Builds service provider metadata for specs
module SamlMetadataHelpers
  POST_BINDING = 'urn:oasis:names:tc:SAML:2.0:bindings:HTTP-POST'.freeze
  REDIRECT_BINDING = 'urn:oasis:names:tc:SAML:2.0:bindings:HTTP-Redirect'.freeze
  GCM = 'http://www.w3.org/2009/xmlenc11#aes256-gcm'.freeze
  CBC = 'http://www.w3.org/2001/04/xmlenc#aes256-cbc'.freeze

  def metadata_xml(body, entity_id: 'urn:example:city:permits', prolog: '<?xml version="1.0"?>')
    <<~XML
      #{prolog}
      <EntityDescriptor xmlns="urn:oasis:names:tc:SAML:2.0:metadata" entityID="#{entity_id}">
        <SPSSODescriptor protocolSupportEnumeration="urn:oasis:names:tc:SAML:2.0:protocol">
          #{Array(body).join("\n")}
        </SPSSODescriptor>
      </EntityDescriptor>
    XML
  end

  def key_xml(*pems, use: nil, methods: [])
    certificates = pems.map do |pem|
      "<ds:X509Certificate>#{pem.gsub(/-----[A-Z ]+-----/, '')}</ds:X509Certificate>"
    end
    <<~XML
      <KeyDescriptor #{"use=\"#{use}\"" if use}>
        <ds:KeyInfo xmlns:ds="http://www.w3.org/2000/09/xmldsig#">
          <ds:X509Data>#{certificates.join}</ds:X509Data>
        </ds:KeyInfo>
        #{methods.map { |method| "<EncryptionMethod Algorithm=\"#{method}\"/>" }.join}
      </KeyDescriptor>
    XML
  end

  def acs_xml(location, binding: POST_BINDING, index: 0, default: nil)
    is_default = "isDefault=\"#{default}\"" unless default.nil?
    "<AssertionConsumerService Binding=\"#{binding}\" Location=\"#{location}\" " \
      "index=\"#{index}\" #{is_default}/>"
  end

  def logout_xml(location, binding: POST_BINDING, response: nil)
    response_location = "ResponseLocation=\"#{response}\"" if response
    "<SingleLogoutService Binding=\"#{binding}\" Location=\"#{location}\" #{response_location}/>"
  end

  def fingerprint(pem)
    OpenSSL::Digest::SHA256.hexdigest(OpenSSL::X509::Certificate.new(pem).to_der)
  end
end

RSpec.configure do |config|
  config.include SamlMetadataHelpers
end
