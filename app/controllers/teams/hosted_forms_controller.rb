module Teams
  # Where a team writes, publishes and retires the forms that people send it through Login.gov.
  class HostedFormsController < HostedFormsBaseController
    include ModelChanges

    before_action :load_hosted_form, except: %i[index new create]
    before_action :authorize_view, only: %i[index show]
    before_action :authorize_manage, except: %i[index show]

    def index
      @hosted_forms = @team.hosted_forms.includes(:published_versions, :questions).order(:name)
      @keyring = HostedFormKeyring.new(@team)
    end

    def show
      @keyring = HostedFormKeyring.new(@team)
    end

    def new
      @hosted_form = HostedForm.new(acr_values: HostedForm::ACCOUNT, retention_days: 30)
    end

    def edit; end

    def create
      @hosted_form = HostedForm.new(hosted_form_params)
      save_and_redirect(:new, t('.success'))
    end

    def update
      @hosted_form.assign_attributes(hosted_form_params)
      save_and_redirect(:edit, t('.success'))
    end

    # People may have sent a form that was published, so that kind is retired.
    def destroy
      if @hosted_form.published?
        flash[:error] = t('.published')
        return redirect_to team_hosted_form_path(@team, @hosted_form.uuid)
      end

      log.hosted_form_destroyed(changes: changes_to_log(@hosted_form))
      @hosted_form.destroy!
      flash[:success] = t('.success', name: @hosted_form.name)
      redirect_to team_hosted_forms_path(@team)
    end

    def publish
      outcome = HostedFormPublisher.new(@hosted_form, user: current_user).publish
      if outcome.version
        log.hosted_form_published(
          form_id: @hosted_form.uuid, number: outcome.version.number,
          result: outcome.result.to_s, team_id: @team.id
        )
      end
      flash[outcome.published? ? :success : :error] = t(
        ".#{outcome.result}",
        number: (outcome.version || @hosted_form.latest_version)&.number,
        problems: outcome.problems.to_sentence,
      )
      redirect_to team_hosted_form_path(@team, @hosted_form.uuid)
    end

    def retire_confirm; end

    def retire
      if HostedFormPublisher.new(@hosted_form, user: current_user).retire
        log.hosted_form_retired(form_id: @hosted_form.uuid, team_id: @team.id)
        flash[:success] = t('.success')
      else
        flash[:error] = t('.failed')
      end
      redirect_to team_hosted_form_path(@team, @hosted_form.uuid)
    end

    private

    def save_and_redirect(page, success)
      changes = changes_to_log(@hosted_form)
      if @hosted_form.save
        log.hosted_form_changed(changes: changes.merge('id' => @hosted_form.id))
        flash[:success] = success
        redirect_to team_hosted_form_path(@team, @hosted_form.uuid)
      else
        render page, status: :unprocessable_content
      end
    end

    def hosted_form_params
      permitted = params.require(:hosted_form).permit(
        :name, :service_provider_id, :notice, :statement, :acr_values, :retention_days,
        :sign_in_again, shares: []
      )
      # Only ever one of this team's configurations.
      if permitted.key?(:service_provider_id)
        permitted[:service_provider] =
          @team.service_providers.find_by(id: permitted.delete(:service_provider_id))
      end
      permitted
    end
  end
end
