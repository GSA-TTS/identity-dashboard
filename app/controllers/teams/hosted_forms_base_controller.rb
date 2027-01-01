module Teams
  # What every page about a team's forms starts with: the flag, the team, and often a form.
  class HostedFormsBaseController < AuthenticatedController
    before_action :render_not_found, unless: -> { IdentityConfig.store.hosted_forms_enabled }
    before_action :load_team

    helper HostedFormsHelper

    private

    def load_team
      @team = policy_scope(Team).find_by_id_or_uuid(params[:team_id]) # rubocop:disable Rails/DynamicFindBy
      render_not_found unless @team
    end

    def load_hosted_form
      @hosted_form = @team.hosted_forms.find_by(uuid: params[:hosted_form_id] || params[:id])
      render_not_found unless @hosted_form
    end

    def authorize_view
      authorize @team, :view_hosted_forms?
    end

    def authorize_manage
      authorize @team, :manage_hosted_forms?
    end

    def render_not_found
      render file: 'public/404.html', status: :not_found, layout: false
    end
  end
end
