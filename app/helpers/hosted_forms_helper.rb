module HostedFormsHelper # :nodoc:
  STATUS_TAGS = {
    'draft' => 'bg-base-dark',
    'published' => 'bg-success-dark',
    'unconfirmed' => 'bg-secondary-dark',
    'retired' => 'bg-base-dark',
  }.freeze

  # A field in the design system's markup. Its hint and its errors are tied to the control, so a
  # screen reader says them with it.
  #
  # Yields the options that the control needs for that.
  def hosted_form_field(form, attribute, label, hint: nil, required: false)
    errors = form.object.errors[attribute]
    id = form.field_id(attribute)
    parts = []
    parts << tag.div(hint, class: 'usa-hint', id: "#{id}_hint") if hint
    parts << tag.p(errors.to_sentence, class: 'usa-error-message', id: "#{id}_error") if errors.any?

    tag.div(class: class_names('usa-form-group', 'usa-form-group--error': errors.any?)) do
      concat(hosted_form_label(form, attribute, label, required:, error: errors.any?))
      parts.each { |part| concat(part) }
      described_by = [("#{id}_hint" if hint), ("#{id}_error" if errors.any?)].compact.join(' ')
      aria = {
        describedby: described_by.presence, invalid: errors.any?, required: required || nil
      }.compact
      concat(capture { yield(aria:) })
    end
  end

  def hosted_form_status_tag(hosted_form)
    status = hosted_form.status
    tag.span(
      t("teams.hosted_forms.status.#{status}", number: hosted_form.latest_version&.number),
      class: class_names('usa-tag', STATUS_TAGS.fetch(status)),
    )
  end

  # Where a person opens the form. The app takes this link.
  def hosted_form_link(hosted_form)
    URI.join(IdentityConfig.store.idp_url, "/forms/#{hosted_form.uuid}").to_s
  end

  # The pages and the code that runs in the browser both write a time this way, so a submission has
  # the same one wherever it is named.
  def hosted_form_time(time)
    time.utc.strftime('%B %-d, %Y at %-I:%M %p UTC')
  end

  def hosted_form_date(time)
    time.utc.strftime('%B %-d, %Y')
  end

  def short_key_id(kid)
    kid.to_s.first(8)
  end

  # Which of the team's keys something is sealed to, in words.
  def hosted_form_key_name(kid, keyring)
    role = keyring.keys.find { |key| key.kid == kid }&.role
    t("teams.hosted_form_keys.roles.#{role || 'earlier'}", kid: short_key_id(kid))
  end

  private

  def hosted_form_label(form, attribute, label, required:, error:)
    form.label(attribute, class: class_names('usa-label', 'usa-label--error': error)) do
      concat(label)
      if required
        concat(' ')
        concat(tag.abbr('*', class: 'text-secondary-dark text-no-underline', title: 'required'))
      end
    end
  end
end
