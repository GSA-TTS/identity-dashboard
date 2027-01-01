class TeamPolicy < BasePolicy # :nodoc: all
  include TeamHelper

  def all?
    user_has_login_staff_role?
  end

  def create?
    return user_has_login_admin_role? if IdentityConfig.store.prod_like_env

    user_has_login_admin_role? || user_is_gov_partner?
  end

  def destroy?
    return user_has_login_admin_role? if IdentityConfig.store.prod_like_env

    edit?
  end

  def edit?
    user_has_login_admin_role? || (team_membership && team_membership.role_name == 'partner_admin')
  end

  def index?
    true
  end

  def new?
    return user_has_login_admin_role? if IdentityConfig.store.prod_like_env

    user_has_login_admin_role? || user_is_gov_partner?
  end

  def show?
    in_team? || user_has_login_staff_role?
  end

  alias update? edit?

  def manage_users?
    edit? || user.logingov_readonly?
  end

  # Login.gov staff can see a team's forms, which are public once they are published. Someone who is
  # on a team only for its reports can't, as with its configurations.
  def view_hosted_forms?
    hosted_forms? && (user_has_login_staff_role? || view_hosted_form_submissions?)
  end

  def manage_hosted_forms?
    hosted_forms? && edit?
  end

  # Whoever sets a key can read what is sealed to it from then on. So that is for the team's own
  # admins, and not for Login.gov's.
  def change_hosted_form_keys?
    hosted_forms? && role_name == 'partner_admin'
  end

  # That something was sent, and when, is for the team alone. Nobody can read it without the key.
  def view_hosted_form_submissions?
    hosted_forms? && %w[partner_admin partner_developer partner_readonly].include?(role_name)
  end

  # Opening, answering and deleting Login.gov's copy.
  def handle_hosted_form_submissions?
    hosted_forms? && %w[partner_admin partner_developer].include?(role_name)
  end

  class Scope < BasePolicy::Scope
    def resolve
      return scope if user_has_login_staff_role?

      scope.where(id: user.teams)
    end
  end

  private

  def hosted_forms?
    IdentityConfig.store.hosted_forms_enabled
  end

  # The user's role on this team, and nil when they aren't on it.
  def role_name
    (team_membership || nil)&.role_name
  end

  def team_membership
    record && record.class != Class && TeamMembership.find_by(team: record, user: user)
  end

  def in_team?
    record.users.include?(user)
  end
end
