# The kind of a price in its form, as a segmented control of radio buttons:
# fixed, time-variable with tiers (see PriceTiers), or dynamic from a price
# sensor (see PriceDynamic). The radios send `kind` (see Price#kind=). The
# controller price-kind around the form shows the parts of the chosen kind and
# sets the number of tiers.
#
#   = render Price::Kind::Component.new(form: f, price:)
class Price::Kind::Component < ViewComponent::Base
  # A normal segment of Ui::SegmentedControl, raised while its radio is
  # checked
  SEGMENT_CLASS =
    'relative flex flex-1 items-center justify-center whitespace-nowrap font-medium cursor-pointer transition-colors ' \
    "#{Ui::SegmentedControl::Component::SIZE_CLASSES[:normal][:item]} #{Ui::SegmentedControl::Component::RADIO_CLASS}".freeze

  TRACK_CLASS = "#{Ui::SegmentedControl::Component::SIZE_CLASSES[:normal].values_at(:track, :nav).join(' ')} flex w-full".freeze

  private_constant :SEGMENT_CLASS, :TRACK_CLASS

  def initialize(form:, price:)
    super()
    @form = form
    @price = price
  end

  attr_reader :form, :price

  # Dynamic needs a price sensor. A saved dynamic entry keeps its kind, so
  # the save names the missing sensor.
  # A single kind needs no choice
  def render? = kinds.many?

  def kinds = [:fixed, (:tiered if price.tierable?), (:dynamic if dynamic?)].compact

  def dynamic? = price.dynamic? || Price.price_sensors(price.name).any?

  def checked?(kind) = kind == price.kind
end
