# Compares the settings saved for a production app with the ones the sign-in service uses. The
# answer comes from the sign-in service each time, so it can't drift from what is really live.
class LiveSettings
  Difference = Struct.new(:setting, :live, :saved)

  SETTINGS = %i[
    friendly_name
    agency_id
    active
    ial
    default_aal
    attribute_bundle
    redirect_uris
    certs
    push_notification_url
    post_idv_follow_up_url
    allow_prompt_login
    help_text
  ].freeze
  IDENTITY_VERIFICATION_SETTINGS = %i[failure_to_proof_url].freeze
  OIDC_SETTINGS = %i[pkce].freeze
  SAML_SETTINGS = %i[
    acs_url
    assertion_consumer_logout_service_url
    sp_initiated_login_url
    return_to_sp_url
    block_encryption
    signed_response_message_requested
    email_nameid_format_allowed
  ].freeze
  # Logos are left out of the lists above. Their file names change on the way to production, so a
  # different name doesn't mean a different logo.

  # @return [LiveSettings,nil] nil if the portal doesn't check this app
  def self.for(service_provider)
    return unless IdentityConfig.store.live_settings_check_enabled
    # In the sandbox portal, the sign-in service is the sandbox. It can't say what is in production.
    return unless IdentityConfig.store.prod_like_env
    return if !service_provider.prod_config? || service_provider.moved_to_prod?

    new(service_provider)
  end

  def initialize(service_provider)
    @service_provider = service_provider
  end

  # @return [Symbol] :unknown, :not_live, :waiting or :live
  def state
    return :unknown unless answered?
    return :not_live if live.nil?

    differences.any? ? :waiting : :live
  end

  # @return [Array<Difference>]
  def differences
    return [] unless answered? && live

    @differences ||= compared_settings.filter_map do |setting|
      difference(setting, live[setting], saved[setting])
    end
  end

  # @return [Time,nil] when the live settings last changed
  def live_changed_at
    Time.zone.parse(live[:updated_at].to_s) if answered? && live
  end

  # @return [Symbol] :unknown, :not_live or :live
  def certificate_state(certificate)
    return :unknown unless answered?
    return :not_live if live.nil?

    fingerprints(live[:certs]).include?(fingerprint(certificate)) ? :live : :not_live
  end

  private

  attr_reader :service_provider

  def answered?
    answer.present?
  end

  def live
    answer[:service_provider]
  end

  def saved
    @saved ||= ServiceProviderSerializer.new(service_provider).as_json
  end

  # @return [Hash] empty if the sign-in service didn't answer
  def answer
    @answer ||= fetch
  end

  def fetch
    response = connection.get { |request| request.params = { issuer: service_provider.issuer } }
    raise "Live settings request failed with status: #{response.status}" if response.status != 200

    JSON.parse(response.body, symbolize_names: true).slice(:service_provider).tap do |body|
      raise 'Live settings response has no service_provider' if body.empty?
    end
  rescue StandardError => err
    ::NewRelic::Agent.notice_error(err)
    {}
  end

  def connection
    Faraday.new(
      url: IdentityConfig.store.idp_sp_url,
      headers: { 'X-LOGIN-DASHBOARD-TOKEN' => IdentityConfig.store.dashboard_api_token },
      # In seconds. The page waits for the answer.
      request: { open_timeout: 3, timeout: 3 },
    )
  end

  # Settings that the app's protocol or level of service doesn't use aren't deployed
  def compared_settings
    SETTINGS +
      (service_provider.ial == 2 ? IDENTITY_VERIFICATION_SETTINGS : []) +
      (service_provider.saml? ? SAML_SETTINGS : OIDC_SETTINGS)
  end

  def difference(setting, live_value, saved_value)
    return if comparable(setting, live_value) == comparable(setting, saved_value)

    Difference.new(setting, shown(setting, live_value), shown(setting, saved_value))
  end

  # The same setting can be stored in different ways on each side, such as nil and ''
  def comparable(setting, value)
    case setting
    when :certs then fingerprints(value).sort
    # Nothing, 0 and 1 all mean the lowest level
    when :ial, :default_aal then [value.to_i, 1].max
    else simplify(value)
    end
  end

  def simplify(value)
    case value
    when Hash then value.to_h { |key, item| [key.to_s, simplify(item)] }.compact.presence
    when Array then value.filter_map { |item| simplify(item) }.sort.presence
    # Quotes are removed from the YAML that staff deploy. See ServiceProviderHelper#yamlized_sp
    when String then value.strip.delete('"').presence
    else value.presence
    end
  end

  def shown(setting, value)
    case setting
    when :certs then certificates(value).map { |cert| "Serial number #{cert.serial}" }
    when :agency_id then Agency.find_by(id: value)&.name
    when :attribute_bundle, :redirect_uris then Array(value).compact_blank.sort
    # Too long to show, and formatted as HTML
    when :help_text then nil
    else value
    end
  end

  def certificates(pems)
    Array(pems).compact.map { |pem| OpenSSL::X509::Certificate.new(pem) }
  end

  def fingerprints(pems)
    certificates(pems).map { |cert| fingerprint(cert) }
  end

  def fingerprint(certificate)
    Digest::SHA256.hexdigest(certificate.to_der.to_s)
  end
end
