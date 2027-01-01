module Teams
  # What staff and the person wrote to each other about a submission, still sealed.
  class HostedFormMessagesController < HostedFormsBaseController
    include HostedFormsProxy

    before_action :load_hosted_form
    before_action :authorize_handle_submissions

    def index
      pass_on(client.messages(params[:submission_id]))
    end

    def update
      message = params.slice(:signed_by, :envelopes, :copies)
        .permit(:signed_by, envelopes: {}, copies: {}).to_h.symbolize_keys
      response = client.send_message(params[:submission_id], params[:id], **message)
      log.hosted_form_message_sent(**submission_log(params[:submission_id])) if response.success?
      pass_on(response)
    end
  end
end
