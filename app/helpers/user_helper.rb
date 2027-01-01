module UserHelper # :nodoc:
  def deadline(user)
    (user.created_at + 14.days).strftime('%m/%d/%Y')
  end

  def can_delete_unconfirmed_users?(current_user)
    current_user.logingov_admin?
  end

  # Icon (NDS icon catalog key) that accompanies the sign-in caption
  def sign_in_icon(user)
    return :check_circle_filled if user.uuid?
    return :error_filled if user.unconfirmed?

    :warning_filled
  end

  # Colour treatment for the sign-in icon; the caption always states the status in words
  def sign_in_status(user)
    return 'success' if user.uuid?
    return 'error' if user.unconfirmed?

    'warning'
  end

  def title(user)
    return unless !user.uuid? && user.unconfirmed?

    "Sign-in deadline: #{deadline(user)}"
  end

  def caption(user)
    return 'User has signed in' if user.uuid?
    return 'Unconfirmed user' if user.unconfirmed?

    'User has not yet signed in'
  end

  def alt(user)
    return '' if user.uuid? || !user.unconfirmed?

    "Sign-in deadline: #{deadline(user)}"
  end
end
