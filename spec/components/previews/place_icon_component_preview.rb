# @label PlaceIcon
# @logical_path features/car
# @display max_width 640px
#
# The icon of a place at the start of its row: home, a place with a name, a
# place without a name, and no place at all
class PlaceIconComponentPreview < ViewComponent::Preview
  # Each kind of place, square for a row of a list and round for the pill
  # of a car in the live view
  # @label Kinds
  def kinds
    render_with_template(
      locals: {
        places: {
          'Home' => Place.new(name: 'Home', labels: %w[home]),
          'Office' => Place.new(name: 'Office'),
          'Without a name' => Place.new,
          'No place' => nil,
        },
      },
    )
  end
end
