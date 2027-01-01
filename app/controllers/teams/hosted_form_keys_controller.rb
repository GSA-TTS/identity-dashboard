module Teams
  # A team's keys. They are made in the browser. What comes here is the half that seals things to
  # the team, and the half that opens them stays in a file the team keeps.
  class HostedFormKeysController < HostedFormsBaseController
    before_action :authorize_view, only: :index
    before_action :authorize_change, except: :index
    before_action :load_role, only: %i[edit update]

    def index
      @keyring = HostedFormKeyring.new(@team)
    end

    def edit
      @key = @team.hosted_form_keys.find_or_initialize_by(role: @role)
    end

    def update
      @key = @team.hosted_form_keys.find_or_initialize_by(role: @role)
      @key.assign_attributes(created_by: current_user, issuers: [], **halves)
      return render(:edit, status: :unprocessable_content) unless @key.save

      confirmed = HostedFormKeyring.new(@team).push
      log.hosted_form_key_changed(kid: @key.kid, role: @role, confirmed:, team_id: @team.id)
      flash[:success] = t(".success.#{@role}")
      say_if_unconfirmed(confirmed)
      redirect_to team_hosted_form_keys_path(@team)
    end

    # Tries again after the IdP didn't answer.
    def push
      confirmed = HostedFormKeyring.new(@team).push
      flash[:success] = t('.success') if confirmed
      say_if_unconfirmed(confirmed)
      redirect_to team_hosted_form_keys_path(@team)
    end

    private

    def authorize_change
      authorize @team, :change_hosted_form_keys?
    end

    def load_role
      @role = params[:role]
      render_not_found unless HostedFormKey::ROLES.include?(@role)
    end

    def say_if_unconfirmed(confirmed)
      flash[:error] = t('teams.hosted_form_keys.unconfirmed') unless confirmed
    end

    # The page puts each half in a field of its own, as JSON.
    def halves
      permitted = params.require(:hosted_form_key).permit(*HostedFormKey::PARTS)
      HostedFormKey::PARTS.to_h { |part| [part.to_sym, parse(permitted[part])] }
    end

    def parse(half)
      JSON.parse(half.to_s)
    rescue JSON::ParserError
      {}
    end
  end
end
