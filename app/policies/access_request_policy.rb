class AccessRequestPolicy < BasePolicy # :nodoc: all
  def index?
    AccessRequest.enabled? && user_has_login_staff_role?
  end

  def show?
    index?
  end

  def decide?
    AccessRequest.enabled? && user_has_login_admin_role?
  end

  class Scope < BasePolicy::Scope
    def resolve
      user_has_login_staff_role? ? scope.all : scope.none
    end
  end
end
