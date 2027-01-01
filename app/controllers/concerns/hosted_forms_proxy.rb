# Passes what the browser asks for about a form's submissions to the IdP, and the answer back.
module HostedFormsProxy
  extend ActiveSupport::Concern

  private

  def authorize_view_submissions
    authorize @team, :view_hosted_form_submissions?
  end

  def authorize_handle_submissions
    authorize @team, :handle_hosted_form_submissions?
  end

  def client
    @client ||= HostedFormsClient.new(@hosted_form.service_provider.issuer)
  end

  # @param [HostedFormsClient::Response] response
  def pass_on(response)
    render json: response.body, status: response.status || :bad_gateway
  end

  def submission_log(submission_id)
    { form_id: @hosted_form.uuid, submission_id:, team_id: @team.id }
  end
end
