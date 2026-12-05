# The page behind the tab More of a phone: the secondary items, which do not
# fit into the tab bar, and the items of the menu as a grouped list. The
# desktop has these items in its top bar and never links here.
#
# A view among the secondary items stays a view: it shows no title bar. The
# other secondary items show a title bar without a way back, as they stand on
# their own like a tab. The pages below this one, like the notifications, lead
# back here with a title bar (see the layout).
class MoreController < ApplicationController
  def show
  end

  # The switches of the appearance, one level below this page
  def appearance
  end

  private

  helper_method def title
    t('layout.more')
  end

  # A visitor sees the settings too, and their page asks to log in. Only the
  # overview of the admin has a title bar that leads back here, so only it
  # slides.
  helper_method def system_items
    [
      settings_item.merge(href: settings_path, slide: admin?),
      appearance_item.merge(slide: true, plain: true),
      notifications_item&.merge(slide: true, plain: true),
    ].compact
  end

  # HELIOS and the registration leave the app for a site of their own
  helper_method def solectrus_items
    [helios_item, registration_item&.merge(external: true), about_item].compact
  end

  helper_method def session_link
    session_item.merge(destructive: admin?)
  end

  # The keys of a menu item that a cell of the grouped list takes
  helper_method def cell_args(item)
    item.slice(:name, :icon, :href, :data, :badge_count, :dot, :slide, :plain, :external, :destructive)
  end
end
