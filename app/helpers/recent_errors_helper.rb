module RecentErrorsHelper # :nodoc:
  def recent_errors_time(time)
    time.strftime('%B %-d, %Y at %-I:%M %p %Z')
  end
end
