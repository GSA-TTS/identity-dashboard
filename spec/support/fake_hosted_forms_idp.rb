# Login.gov's half of forms, kept in memory, and the people who send them. It does what
# docs/hosted-forms.md in GSA-TTS/identity-idp says, so a spec can follow a form from the page where
# staff write it to the one where they open what someone sent.
#
#   idp = FakeHostedFormsIdp.new
#   stub_request(:any, /idp.example.com/).to_rack(idp)
#   sent = idp.send_form(form.uuid, answers: { reason: 'Moved' })
class FakeHostedFormsIdp # rubocop:disable Metrics/ClassLength
  attr_reader :forms, :keys, :submissions, :requests
  # Set this to answer everything with an error, such as [503, { error: 'unavailable' }].
  attr_accessor :outage

  def initialize
    @signing_key = OpenSSL::PKey::RSA.new(2048)
    @forms = {}
    @keys = {}
    @submissions = {}
    @requests = []
  end

  # What the IdP publishes at /api/openid_connect/certs.
  def jwks
    [JSON::JWK.new(@signing_key.public_key, kid: 'login-1')]
  end

  # Another key, with the old one no longer published.
  def change_signing_key
    @signing_key = OpenSSL::PKey::RSA.new(2048)
  end

  def call(env)
    request = Rack::Request.new(env)
    body = request.body&.read.to_s
    params = request.params.merge(body.empty? ? {} : JSON.parse(body)).deep_symbolize_keys
    path = request.path_info.delete_prefix('/api/agency/').split('/')
    requests << [request.request_method, *path]
    return answer(*outage) if outage
    if env['HTTP_X_LOGIN_DASHBOARD_TOKEN'] != IdentityConfig.store.dashboard_api_token
      return answer(401, {})
    end

    route(request.request_method, path, params)
  end

  # A person fills in the newest version of a form on their phone and sends it.
  #
  # @param [Hash] answers by the name of the question
  # @param [Hash, nil] identity what they agreed to share from their account
  # @return [Hash] the submission
  def send_form(form_id, answers:, identity: nil, signed: {}, **sealed_too)
    form = forms.fetch(form_id)
    number, version = form[:versions].max_by(&:first)
    submission = start(form, form_id, number, version)
    seal_identity(submission, identity) if identity
    seal_answers(
      submission,
      types: submission.dig(:form, :digest),
      record: answers,
      documents: [],
      signed: { words: 'I checked these answers and I’m sending them.',
                at: Time.zone.now.iso8601, on: 'phone', also: [], **signed },
      back: SealedEnvelopes.jwk(submission[:phone][:back]),
      **sealed_too,
    )
    submission[:statement] = statement(submission, version)
    submissions[submission[:id]] = submission
  end

  # The person writes back about something they sent.
  def reply(submission, text, about: nil)
    id = SecureRandom.uuid
    envelopes = seal_to_agency(submission, { kind: 'reply', about:, text: }, about: id)
    submission[:received] << { id:, sent_at: Time.zone.now.iso8601, expires_at: later, envelopes: }
    id
  end

  # What the person reads on their phone. Collecting it deletes it here.
  def read_messages(submission)
    submission[:sent].filter_map do |message|
      next unless message[:envelopes]

      envelope = message.delete(:envelopes).fetch(submission[:phone][:device].to_sym)
      message[:collected_at] = Time.zone.now.iso8601
      sender = submission[:keys].find { |key| key[:kid] == message[:signed_by] }[:sign]
      SealedEnvelopes.open(
        envelope,
        key: submission[:phone][:back], sender:, context: notice_context(submission, message[:id]),
      )
    end
  end

  private

  def route(method, path, params)
    case [method, *path]
    in ['PUT', 'forms', id] then update_form(id, params)
    in ['PUT', 'form_keys'] then replace_keys(params)
    in ['GET', 'form_submissions'] then list(params)
    in ['GET', 'form_submissions', id] then pick_up(find(id, params))
    in ['PUT', 'form_submissions', id, 'acknowledgement'] then acknowledge(find(id, params))
    in ['GET', 'form_submissions', id, 'messages'] then messages(find(id, params))
    in ['PUT', 'form_submissions', id, 'messages', message_id]
      take_message(find(id, params), message_id, params)
    in ['DELETE', 'form_submissions', id, 'messages', message_id]
      delete_message(find(id, params), message_id)
    end
  rescue KeyError
    answer(404, { error: 'not_found' })
  end

  def answer(status, body)
    [status, { 'Content-Type' => 'application/json' }, [body.to_json]]
  end

  def update_form(id, params)
    form = forms[id] ||= { issuer: params[:issuer], versions: {} }
    form[:retired] = params[:retired]
    version = params[:version]
    form[:versions][version[:number]] = version if version
    answer(200, { id:, version: version && version[:number] })
  end

  def replace_keys(params)
    keys[params[:issuer]] = %i[current spare].filter_map do |role|
      halves = params[role]
      { kid: SealedEnvelopes.kid(halves[:seal]), role:, **halves } if halves
    end
    answer(200, { keys: keys[params[:issuer]].map { |key| key.slice(:kid, :role) } })
  end

  def find(id, params)
    submission = submissions.fetch(id)
    raise KeyError if submission[:issuer] != params[:issuer]

    submission
  end

  def list(params)
    found = submissions.values.select do |submission|
      submission[:issuer] == params[:issuer] && submission.dig(:form, :id) == params[:form] &&
        submission[:status] == params[:status]
    end
    answer(200, { submissions: found.map { |submission| summary(submission) }, next: nil })
  end

  def summary(submission)
    waiting = submission[:received].count { |message| message[:envelopes] }
    submission.slice(:id, :form, :status, :sealed_to, :submitted_at, :expires_at, :acknowledged_at)
      .merge(messages_waiting: waiting)
  end

  def pick_up(submission)
    return answer(410, { error: submission[:status] }) if submission[:envelopes].nil?

    submission[:picked_up] = true
    sealed = submission.slice(
      :subject, :keys, :statement, :envelopes, :device_jwk, :identity_envelopes,
      :identity_signing_jwk
    )
    answer(200, { **summary(submission), **sealed })
  end

  def acknowledge(submission)
    return answer(409, { error: 'not_picked_up' }) unless submission[:picked_up]

    submission.merge!(
      status: 'acknowledged', acknowledged_at: Time.zone.now.iso8601,
      envelopes: nil, identity_envelopes: nil
    )
    answer(200, summary(submission))
  end

  def messages(submission)
    answer(
      200,
      {
        messages: submission[:received].select { |message| message[:envelopes] },
        sent: submission[:sent].map { |message| message.except(:envelopes) },
      },
    )
  end

  def take_message(submission, id, params)
    return answer(200, { id: }) if submission[:sent].any? { |message| message[:id] == id }

    submission[:sent] << {
      id:, sent_at: Time.zone.now.iso8601, expires_at: later,
      **params.slice(:signed_by, :envelopes, :copies)
    }
    answer(201, { id: })
  end

  def delete_message(submission, id)
    message = [*submission[:received], *submission[:sent]].find { |each| each[:id] == id }
    message.delete(submission[:sent].include?(message) ? :copies : :envelopes)
    answer(200, {})
  end

  def later
    30.days.from_now.iso8601
  end

  def start(form, form_id, number, version)
    phone = { signer: SealedEnvelopes.new_key, back: SealedEnvelopes.new_key }
    device_jwk = SealedEnvelopes.jwk(phone[:signer])
    agency_keys = keys.fetch(form[:issuer])
    {
      id: SecureRandom.uuid, issuer: form[:issuer], subject: SecureRandom.uuid, status: 'submitted',
      form: { id: form_id, version: number,
              digest: SealedEnvelopes.encode(Digest::SHA256.digest(version[:definition])) },
      submitted_at: Time.zone.now.iso8601, expires_at: later, keys: agency_keys,
      sealed_to: agency_keys.pluck(:kid), device_jwk:, received: [], sent: [],
      phone: { **phone, device: SealedEnvelopes.kid(device_jwk) }
    }
  end

  def seal_answers(submission, **body)
    form = submission[:form]
    submission[:envelopes] = seal_to_agency(
      submission, body, about: submission[:id], under: "#{form[:id]}/#{form[:version]}"
    )
  end

  def seal_to_agency(submission, body, about:, under: submission[:id])
    context = SealedEnvelopes.reply_context(
      **submission.slice(:issuer, :subject),
      about: "form/#{under}/#{about}", device: submission[:phone][:device]
    )
    submission[:keys].to_h do |key|
      envelope = SealedEnvelopes.seal(
        body, recipient: key[:seal], signer: submission[:phone][:signer], context:
      )
      [key[:kid], envelope]
    end
  end

  def seal_identity(submission, identity)
    signer = SealedEnvelopes.new_key
    submission[:identity_signing_jwk] = SealedEnvelopes.jwk(signer)
    submission[:identity_envelopes] = submission[:keys].to_h do |key|
      context = notice_context(submission, 'identity', recipient: key[:kid])
      [key[:kid], SealedEnvelopes.seal(identity, recipient: key[:seal], signer:, context:)]
    end
  end

  def notice_context(submission, about, recipient: submission[:phone][:device])
    SealedEnvelopes.notice_context(
      **submission.slice(:issuer, :subject), about: "form/#{submission[:id]}/#{about}", recipient:,
    )
  end

  def statement(submission, version)
    claims = {
      iss: 'http://idp.example.com/', aud: submission[:issuer], sub: submission[:subject],
      iat: Time.zone.now.to_i, jti: SecureRandom.uuid, acr: version[:acr_values],
      verified_at: (1.year.ago.to_i if version[:acr_values] == HostedForm::VERIFIED),
      submission: submission[:id], form: submission[:form], device: submission[:phone][:device],
      shared: version[:prefill], envelopes: digests(submission[:envelopes]),
      identity: digests(submission[:identity_envelopes])
    }.compact
    JWT.encode(claims, @signing_key, 'RS256', typ: 'form-statement+jwt', kid: 'login-1')
  end

  def digests(envelopes)
    envelopes&.transform_values { |envelope| SealedEnvelopes.digest(envelope) }
  end
end
