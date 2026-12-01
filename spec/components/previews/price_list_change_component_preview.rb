# @label PriceChange
# @logical_path features/settings
# @display max_width 480px
#
# The change of a price against the one before, in percent. A higher
# electricity price is bad and red, a higher feed-in tariff is good and
# green.
class PriceListChangeComponentPreview < ViewComponent::Preview
  # Each direction for both prices, a price without a change, and the first
  # price or a price after zero, which show nothing
  # @label Directions
  def directions
    render_with_template(
      locals: {
        rows: [
          ['Electricity up', price('electricity', 0.3412), price('electricity', 0.3105)],
          ['Electricity down', price('electricity', 0.2890), price('electricity', 0.3412)],
          ['Feed-in up', price('feed_in', 0.0820), price('feed_in', 0.0786)],
          ['Feed-in down', price('feed_in', 0.0786), price('feed_in', 0.1230)],
          ['Unchanged', price('electricity', 0.3105), price('electricity', 0.3102)],
          ['First price', price('electricity', 0.3105), nil],
          ['After a price of zero', price('feed_in', 0.0786), price('feed_in', 0)],
        ],
      },
    )
  end

  private

  def price(name, amount_per_kwh)
    Price.new(name:, amount_per_kwh:, starts_at: Date.new(2025, 1, 1))
  end
end
