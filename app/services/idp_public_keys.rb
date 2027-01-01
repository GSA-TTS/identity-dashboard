# Ideally this could share an implementation with OmniAuth::LoginDotGov::IdpConfiguration
# However at this time, that class only exposes one public key
class IdpPublicKeys
  CACHE_KEY = 'idp-public-keys'.freeze
  CACHE_TIME = 12.hours

  # @return [Array<OpenSSL::PKey::PKey>]
  def self.all
    jwks.map(&:to_key)
  end

  # @param [String, nil] including The ID of a key that should be among them. If it isn't, the IdP
  #   may have changed its keys since these were cached, so it is asked again.
  # @return [Array<JSON::JWK>]
  def self.jwks(including: nil)
    # PKeys don't serialize, so we cache the JWKs
    cached = Rails.cache.fetch(CACHE_KEY, expires_in: CACHE_TIME) { new.load_all }
    return cached if including.nil? || cached.any? { |jwk| jwk[:kid] == including }

    new.load_all.tap { |fresh| Rails.cache.write(CACHE_KEY, fresh, expires_in: CACHE_TIME) }
  end

  attr_reader :idp_url

  def initialize(idp_url: Rails.configuration.oidc['idp_url'])
    @idp_url = idp_url
  end

  # @return [Array<JSON::JWK>]
  def load_all
    jwks_configuration[:keys].map do |key_data|
      JSON::JWK.new(key_data)
    end
  end

  def openid_configuration
    @openid_configuration ||= JSON.parse(
      Faraday.get(URI.join(idp_url, '.well-known/openid-configuration')).body,
      symbolize_names: true,
    )
  end

  def jwks_configuration
    @jwks_configuration ||= JSON.parse(
      Faraday.get(openid_configuration[:jwks_uri]).body,
      symbolize_names: true,
    )
  end
end
