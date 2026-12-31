module Teams
  # Lets a team manage the named employees its agency has authorized to verify a
  # person in front of them with the Login with America app. Every change pushes the
  # team's whole roster to the IdP, so a removal takes effect there at once.
  class VerifierAgentsController < AuthenticatedController
    include ModelChanges

    before_action :render_not_found, unless: -> { IdentityConfig.store.verifier_agents_enabled }
    before_action :load_team
    before_action :authorize_view, only: %i[index]
    before_action :authorize_manage, except: %i[index]

    helper_method :can_manage?

    def index
      @verifier_agents = @team.verifier_agents.order(:name)
    end

    def new
      @verifier_agent = @team.verifier_agents.build(expires_at: default_expiry)
    end

    def create
      @verifier_agent = @team.verifier_agents.build(
        **verifier_agent_params, created_by: current_user,
      )

      if @verifier_agent.save
        log.verifier_agent_created(changes: changes_to_log(@verifier_agent))
        push_and_redirect(t('.success', name: @verifier_agent.name))
      else
        render :new, status: :unprocessable_content
      end
    end

    # The one thing that changes on a verifier is their yearly assessment. Anything
    # else is a new authorization: remove them and add them again.
    def edit
      @verifier_agent = find_agent
      render_not_found unless @verifier_agent
    end

    def update
      @verifier_agent = find_agent
      return render_not_found unless @verifier_agent

      @verifier_agent.trained_on = parse_date(params.dig(:verifier_agent, :trained_on))&.to_date
      if @verifier_agent.save
        log.verifier_agent_updated(changes: changes_to_log(@verifier_agent))
        push_and_redirect(t('.success', name: @verifier_agent.name))
      else
        render :edit, status: :unprocessable_content
      end
    end

    def remove_confirm
      @verifier_agent = find_agent
      render_not_found unless @verifier_agent
    end

    def destroy
      agent = find_agent
      return render_not_found unless agent

      changes = changes_to_log(agent)
      agent.destroy!
      log.verifier_agent_destroyed(changes:)
      push_and_redirect(t('teams.verifier_agents.remove.success', name: agent.name))
    end

    def can_manage?
      policy(@team).manage_verifier_agents?
    end

    private

    # Every change sends the whole roster to the IdP straight away.
    def push_and_redirect(success)
      result = VerifierAgentRosterPusher.push(@team)
      flash[:success] = success
      flash[:error] = t('teams.verifier_agents.push_failed') unless result.success?
      redirect_to team_verifier_agents_path(@team)
    end

    def render_not_found
      render file: 'public/404.html', status: :not_found, layout: false
    end

    def load_team
      @team = policy_scope(Team).find_by_id_or_uuid(params[:team_id]) # rubocop:disable Rails/DynamicFindBy
      render_not_found unless @team
    end

    def authorize_view
      authorize @team, :view_verifier_agents?
    end

    def authorize_manage
      authorize @team, :manage_verifier_agents?
    end

    def find_agent
      @team.verifier_agents.find_by(uuid: params[:id].to_s)
    end

    def default_expiry
      90.days.from_now.end_of_day
    end

    def verifier_agent_params
      permitted = params.require(:verifier_agent).permit(:name, :email, :login_uuid, :location_id,
  :expires_on, :trained_on)
      expires_on = permitted.delete(:expires_on)
      permitted[:trained_on] = parse_date(permitted[:trained_on])&.to_date
      permitted[:expires_at] = parse_date(expires_on)&.end_of_day
      permitted
    end

    def parse_date(value)
      Date.iso8601(value.to_s).in_time_zone
    rescue Date::Error
      nil
    end
  end
end
