# The IdP's endpoints for agencies that collect forms, called for one configuration's issuer. The
# contract is docs/hosted-forms.md in GSA-TTS/identity-idp.
#
# What people sent is still sealed when it passes through here, and it isn't kept.
class HostedFormsClient
  Response = Struct.new(:status, :body, keyword_init: true) do
    def success?
      (200..299).cover?(status)
    end

    # @return [String, nil] the IdP's word for what went wrong
    def error
      body['error']
    end
  end

  # The portal gives up on a request of its own after 15 seconds.
  TIMEOUT_SECONDS = 10

  def initialize(issuer)
    @issuer = issuer
  end

  # @param [HostedFormVersion] version
  def publish(version)
    request(:put, ['forms', version.hosted_form.uuid], retired: false, version: version.to_push)
  end

  def retire(form_id)
    request(:put, ['forms', form_id], retired: true)
  end

  # @param [Hash, nil] spare without one, the IdP stops using the spare it had
  def replace_keys(current:, spare:)
    request(:put, ['form_keys'], current:, spare:)
  end

  def submissions(form_id:, status: nil, after: nil)
    request(:get, ['form_submissions'], { form: form_id, status:, after: }.compact)
  end

  # Takes a sealed copy. The IdP notes that it was picked up.
  def submission(id)
    request(:get, ['form_submissions', id])
  end

  # Says that the agency has it, so the IdP deletes its copy.
  def acknowledge(id)
    request(:put, ['form_submissions', id, 'acknowledgement'])
  end

  def messages(id)
    request(:get, ['form_submissions', id, 'messages'])
  end

  def send_message(id, message_id, **message)
    request(:put, ['form_submissions', id, 'messages', message_id], **message)
  end

  def delete_message(id, message_id)
    request(:delete, ['form_submissions', id, 'messages', message_id])
  end

  private

  attr_reader :issuer

  # @param [Array<String>] path where every second part is an ID
  def request(method, path, params = {})
    return Response.new(status: 404, body: { 'error' => 'not_found' }) unless ids?(path)

    url = [IdentityConfig.store.idp_hosted_forms_url, *path].join('/')
    response = connection.run_request(method, url, nil, nil) do |req|
      if %i[get delete].include?(method)
        req.params = { issuer:, **params }
      else
        req.body = { issuer:, **params }.to_json
      end
    end
    Response.new(status: response.status, body: parse(response.body))
  rescue StandardError => err
    ::NewRelic::Agent.notice_error(err)
    Response.new(status: nil, body: {})
  end

  def connection
    Faraday.new(
      headers: {
        'X-LOGIN-DASHBOARD-TOKEN' => IdentityConfig.store.dashboard_api_token,
        'Content-Type' => 'application/json',
        'Accept' => 'application/json',
      },
      request: { timeout: TIMEOUT_SECONDS, open_timeout: 5 },
    )
  end

  # They come from the address bar, so nothing else gets into a path as one.
  def ids?(path)
    path.select.with_index { |_part, index| index.odd? }.all?(ApplicationRecord::UUID_REGEX)
  end

  def parse(body)
    parsed = JSON.parse(body.presence || '{}')
    parsed.is_a?(Hash) ? parsed : {}
  rescue JSON::ParserError
    {}
  end
end
