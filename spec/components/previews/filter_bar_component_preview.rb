# @label FilterBar
# @logical_path components/navigation
#
# The notice above a filtered list: each part of the filter as a pill with an
# x that removes this part, and a link that clears the whole filter. Below
# sm, the link shows its x alone. The links lead to the list of the cash
# flows (see PreviewFilterPath).
class FilterBarComponentPreview < ViewComponent::Preview
  # @label Category and year
  # @display max_width 720px
  def default
    bar(CashFlow::Filter.new(categories: ['investment'], from: Date.new(2025, 1, 1), to: Date.new(2025, 12, 31)))
  end

  # The pills wrap, the link stays at the right
  # @label Categories and a range
  # @display max_width 480px
  def range
    bar(CashFlow::Filter.new(categories: %w[subsidy refund compensation], from: Date.new(2025, 3, 1), to: Date.new(2025, 9, 30)))
  end

  # A filter with a member of its own, like the car of the payments, adds a
  # pill for it before the categories
  # @label Member of its own
  # @display max_width 720px
  def member
    bar(Car::PaymentFilter.new(categories: ['charging_fees']), category_pill: Car::PaymentCategoryPill::Component, member: 'Family car')
  end

  # Ui::FilterBar::Dates: a calendar year, a range, or one end of it
  # @label Part: dates
  # @display max_width 720px
  def dates
    render_with_template
  end

  # Ui::FilterBar::Pill: with or without an icon, with or without the x
  # @label Part: pill
  # @display max_width 720px
  def pill
    render_with_template
  end

  private

  def bar(filter, category_pill: CashFlow::CategoryPill::Component, member: nil)
    render_with_template(template: 'filter_bar_component_preview/bar', locals: { filter:, category_pill:, member: })
  end
end
