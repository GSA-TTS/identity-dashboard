# Pushes a team's whole verifier roster to the IdP, the way ServiceProviderUpdater
# pushes service providers. The push replaces that team's roster at the IdP, so a
# removed agent is gone there as soon as this returns. The IdP answers with which
# entries matched a Login.gov account; those answers are kept on each record.
class VerifierAgentRosterPusher
  Result = Struct.new(:status, :linked, keyword_init: true) do
    def success?
      status == 200
    end
  end

  def self.push(team)
    new(team).push
  end

  def initialize(team)
    @team = team
  end

  def push
    response = conn.put { |req| req.body = body.to_json }
    Result.new(status: response.status, linked: settle(response))
  rescue StandardError => err
    notice(err)
    Result.new(status: nil, linked: {})
  end

  def body
    {
      team_uuid: team.uuid,
      agency_id: team.agency_id,
      agents: VerifierAgent.where(group_id: team.id).active.order(:id).map(&:to_push),
    }
  end

  private

  attr_reader :team

  def conn
    Faraday.new(
      url: IdentityConfig.store.idp_verifier_agents_url,
      headers: {
        'X-LOGIN-DASHBOARD-TOKEN' => IdentityConfig.store.dashboard_api_token,
        'Content-Type' => 'application/json',
      },
    )
  end

  def settle(response)
    if response.status == 200
      parse_linked(response).tap { |linked| record(linked) }
    else
      notice(StandardError.new("VerifierAgentRosterPusher failed with status: #{response.status}"))
      {}
    end
  end

  def parse_linked(response)
    Array(JSON.parse(response.body.to_s)['agents']).to_h do |agent|
      [agent['id'], agent['linked'] == true]
    end
  rescue JSON::ParserError
    {}
  end

  # Read fresh from the table: the team's cached association may still hold a removed agent.
  def record(linked)
    now = Time.zone.now
    VerifierAgent.where(group_id: team.id).find_each do |agent|
      agent.update_columns(linked: linked[agent.uuid], pushed_at: now) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def notice(error)
    ::NewRelic::Agent.notice_error(error)
  end
end
