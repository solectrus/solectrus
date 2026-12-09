# The hint on the outdated database images (see
# Banner::OutdatedStack::Component) and its "remind me later".
#
# The hint sits in a Turbo frame that loads `show` again when the tab comes
# back, like from HELIOS after an update. `show` reads the running versions
# now, so the hint goes away without a reload once the update is done.
#
# The checks of the registration and the sponsoring are skipped, because each
# of them redirects before the action and would leave the hint unanswered.
class OutdatedStackController < ApplicationController
  skip_before_action :check_for_registration
  skip_before_action :check_for_sponsoring

  # A visitor without the admin login gets an empty frame, like after the
  # session ended, and no redirect the frame could not show
  before_action :admin_required!, only: :snooze

  def show
    # ApplicationHelper#outdated_stack reads it
    @outdated_stack = UpdateCheck.outdated_stack(fresh: true) if admin?
  end

  def snooze
    UpdateCheck.snooze_outdated_stack!

    redirect_back_or_to(root_path, status: :see_other)
  end
end
