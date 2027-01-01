module Teams
  # What people sent to a form. The list says that something came and when. Everything else is
  # sealed, and is opened by app/javascript/hosted_forms in the browser of someone who has the
  # team's key. It passes through here on its way and isn't kept or logged.
  class HostedFormSubmissionsController < HostedFormsBaseController
    include HostedFormsProxy

    STATUSES = %w[submitted acknowledged expired].freeze

    before_action :load_hosted_form
    before_action :authorize_view_submissions, only: :index
    before_action :authorize_handle_submissions, except: :index

    def index
      @status = STATUSES.include?(params[:status]) ? params[:status] : STATUSES.first
      @keyring = HostedFormKeyring.new(@team)
      response = client.submissions(
        form_id: @hosted_form.uuid, status: @status, after: params[:after].presence,
      )
      @reached = response.success?
      @submissions = Array(response.body['submissions'])
      @next = response.body['next']
      @inbox = inbox
    end

    # Everything about one submission, in one request. The portal limits how many a browser can make
    # in a minute, and staff may be saving a lot of these.
    def show
      response = client.submission(params[:id])
      return pass_on(response) unless response.success?

      messages = client.messages(params[:id])
      return pass_on(messages) unless messages.success?

      log.hosted_form_picked_up(**submission_log(params[:id]))
      render json: {
        submission: response.body,
        messages: messages.body,
        definition: definition_for(response.body),
        jwks: login_keys(including: statement_kid(response.body)),
      }
    end

    # The team has saved this, so Login.gov deletes its copy. The page says which messages it saved,
    # so one that came in the meantime is left alone.
    def acknowledge
      response = client.acknowledge(params[:id])
      return pass_on(response) unless response.success?

      log.hosted_form_acknowledged(**submission_log(params[:id]))
      saved = Array(params[:messages]).grep(ApplicationRecord::UUID_REGEX)
      saved.each { |message_id| client.delete_message(params[:id], message_id) }
      pass_on(response)
    end

    private

    # What the page's code needs to open and answer these. All of it is public.
    def inbox
      {
        issuer: @hosted_form.service_provider.issuer,
        form: { id: @hosted_form.uuid, name: @hosted_form.name },
        url: team_hosted_form_submissions_path(@team, @hosted_form.uuid),
        keys: @keyring.keys.map { |key| { kid: key.kid, role: key.role, seal: key.seal } },
        jwks: login_keys,
        text: t('teams.hosted_form_submissions.page'),
      }
    end

    # Login.gov's own public keys, for checking its statement about who sent something.
    def login_keys(**)
      IdpPublicKeys.jwks(**)
    rescue StandardError => err
      ::NewRelic::Agent.notice_error(err)
      []
    end

    def statement_kid(submission)
      JWT.decode(submission['statement'].to_s, nil, false).last['kid']
    rescue JWT::DecodeError
      nil
    end

    # The version that these answers are to, which may not be the newest.
    def definition_for(submission)
      @hosted_form.published_versions.find_by(number: submission.dig('form', 'version'))&.definition
    end
  end
end
