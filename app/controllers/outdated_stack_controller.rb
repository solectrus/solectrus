# The "remind me later" of the hint on the outdated database images (see
# Banner::OutdatedStack::Component).
#
# The checks of the registration and the sponsoring are skipped, because each
# of them redirects before the action and would leave the hint unanswered.
class OutdatedStackController < ApplicationController
  skip_before_action :check_for_registration
  skip_before_action :check_for_sponsoring

  before_action :admin_required!

  def snooze
    UpdateCheck.snooze_outdated_stack!

    redirect_back_or_to(root_path, status: :see_other)
  end
end
