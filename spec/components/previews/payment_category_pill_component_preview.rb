# @label PaymentCategoryPill
# @logical_path features/settings
#
# The category of a payment as a badge: an expense red, an income green
class PaymentCategoryPillComponentPreview < ViewComponent::Preview
  # Every category of the payments of the heat pump and of a car
  # @label Categories
  def categories
    render_with_template(locals: { payment_classes: [Heatpump::Payment, Car::Payment] })
  end

  # In the filter of a list, the pill gets a small x that removes it
  # @label With a remove link
  def with_remove_link
    render PaymentCategoryPill::Component.new(category: Car::Payment::INCOMES.first, payment_class: Car::Payment, remove_path: '#')
  end
end
