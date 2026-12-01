class Nav::Top::Component < ViewComponent::Base
  renders_many :primary_items, Ui::MenuItem::Component
  renders_many :secondary_items, Ui::MenuItem::Component
  renders_one :sub_nav

  def initialize(unread_count:, compact: false)
    super()
    @compact = compact
    @unread_count = unread_count
  end

  attr_reader :compact, :unread_count

  def root_item
    primary_items.first
  end

  def primary_items_without_root
    primary_items.drop(1)
  end

  def helios_dot?
    secondary_items.any?(&:dot)
  end

  # Nested component for rendering navigation items
  class ItemsComponent < ViewComponent::Base
    def initialize(items:)
      super()
      @items = items
    end

    def call
      safe_join(
        @items.map do |item|
          item.call(with_icon: true, css_extra: css_classes_for_item(item))
        end,
      )
    end

    private

    def css_classes_for_item(item)
      [
        'rounded-control py-2 px-3 click-animation',
        (
          if item.current
            'bg-chrome-current focus-ring-chrome'
          else
            'lg:hover:text-on-chrome lg:hover:bg-chrome-control focus-ring-chrome'
          end
        ),
      ]
    end
  end
end
