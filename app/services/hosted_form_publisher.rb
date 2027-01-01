# Publishes a form. It keeps a version that never changes, and gives that to the IdP along with the
# team's keys.
class HostedFormPublisher
  # result: :published, or why not
  #   :no_key, :no_questions, :unchanged   nothing was sent
  #   :unknown_issuer                      the IdP doesn't have the configuration yet
  #   :refused                             the IdP said no, and `problems` has its reasons
  #   :unconfirmed                         nobody knows if the IdP has it, so send it again
  Outcome = Struct.new(:result, :version, :problems, keyword_init: true) do
    def published?
      result == :published
    end
  end

  def initialize(form, user:)
    @form = form
    @user = user
  end

  def publish
    return outcome(:no_key) if keyring.current.nil?
    return outcome(:no_questions) if HostedFormDefinition.new(form).fields.empty?
    unless form.changed_since_published?
      return up_to_date? ? outcome(:unchanged) : push(form.latest_version)
    end

    push(
      form.published_versions.create!(
        number: form.latest_version&.number.to_i + 1, published_by: user, **form.to_version,
      ),
    )
  end

  # The IdP hears first, so the form is never shown as retired here while people can still send it.
  def retire
    return false unless client.retire(form.uuid).success?

    form.update!(retired_at: Time.zone.now)
  end

  private

  attr_reader :form, :user

  def up_to_date?
    form.latest_version.confirmed_at.present? && form.retired_at.nil?
  end

  def push(version)
    response = keyring.push_to(issuer)
    response = client.publish(version) if response.success?

    if response.success?
      version.update!(confirmed_at: Time.zone.now)
      form.update!(retired_at: nil)
      outcome(:published, version)
    elsif %w[invalid unknown_issuer].include?(response.error)
      discard(version)
      result = response.error == 'invalid' ? :refused : :unknown_issuer
      outcome(result, version, problems_in(response))
    else
      outcome(:unconfirmed, version)
    end
  end

  # Nobody was given this version, so its number can be used again.
  def discard(version)
    version.destroy! if version.confirmed_at.nil?
    form.published_versions.reset
  end

  def problems_in(response)
    response.body['errors'].to_h.flat_map do |field, messages|
      Array(messages).map { |message| "#{field.humanize} #{message}" }
    end
  end

  def outcome(result, version = nil, problems = [])
    Outcome.new(result:, version:, problems:)
  end

  def keyring
    @keyring ||= HostedFormKeyring.new(form.team)
  end

  def client
    HostedFormsClient.new(issuer)
  end

  def issuer
    form.service_provider.issuer
  end
end
