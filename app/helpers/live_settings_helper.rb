module LiveSettingsHelper # :nodoc:
  def live_settings_value(value)
    case value
    when true then 'Yes'
    when false then 'No'
    when Array then value.any? ? safe_join(value, tag.br) : t('live_settings.blank')
    else value.presence || t('live_settings.blank')
    end
  end

  def live_settings_time(time)
    time&.strftime('%B %-d, %Y at %-I:%M %p %Z')
  end
end
