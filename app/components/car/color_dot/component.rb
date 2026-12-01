# A dot in the color of a car, like before its name in a tooltip. A thin ring
# keeps a light color visible on a light ground.
class Car::ColorDot::Component < ViewComponent::Base
  def initialize(car:)
    super()
    @car = car
  end

  def call
    render Ui::Dot::Component.new(class: 'car-color bg-current ring-1 ring-fg/15', style: "--car-color: #{@car.display_color}")
  end
end
