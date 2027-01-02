# The errors that the sign-in service counted in an app's requests over the last few days
class RecentErrors
  Error = Struct.new(:step, :parameter, :message, :documentation_url, :times, :last_seen_at,
                     keyword_init: true)

  TIMEOUT_SECONDS = 3
  DOCUMENTATION_HOST = 'https://developers.login.gov/'.freeze

  # @return [RecentErrors,nil] nil if the portal doesn't show errors
  def self.for(service_provider)
    return unless IdentityConfig.store.recent_errors_enabled

    new(service_provider)
  end

  def initialize(service_provider)
    @service_provider = service_provider
  end

  # @return [Boolean] false if the sign-in service didn't answer, which doesn't mean no errors
  def available?
    answer.present?
  end

  # @return [Array<Error>]
  def all
    return [] unless available?

    @all ||= answer[:errors].map do |error|
      Error.new(
        step: error[:step],
        parameter: error[:parameter],
        message: error[:message],
        documentation_url: documentation_url(error[:documentation_url]),
        times: error[:count],
        last_seen_at: Time.zone.parse(error[:last_seen_at]),
      )
    end
  end

  def days
    answer[:days]
  end

  def checked_at
    Time.zone.parse(answer[:checked_at]) if available?
  end

  private

  attr_reader :service_provider

  # @return [Hash] empty if the sign-in service didn't answer
  def answer
    @answer ||= fetch
  end

  def fetch
    response = connection.get { |request| request.params = { issuer: service_provider.issuer } }
    raise "Recent errors request failed with status: #{response.status}" if response.status != 200

    JSON.parse(response.body, symbolize_names: true).tap do |body|
      raise 'Recent errors response has no errors' unless body.is_a?(Hash) && body[:errors]
    end
  rescue StandardError => err
    ::NewRelic::Agent.notice_error(err)
    {}
  end

  def connection
    Faraday.new(
      url: "#{IdentityConfig.store.idp_sp_url}/recent_errors",
      headers: { 'X-LOGIN-DASHBOARD-TOKEN' => IdentityConfig.store.dashboard_api_token },
      request: { open_timeout: TIMEOUT_SECONDS, timeout: TIMEOUT_SECONDS },
    )
  end

  def documentation_url(url)
    url if url.to_s.start_with?(DOCUMENTATION_HOST)
  end
end
