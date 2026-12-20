# A filter of a list (see ListFilter) with a car besides the categories and the
# dates. A Data with the members `car`, `categories`, `from` and `to` includes
# it. A car that is not configured stays out.
module CarListFilter
  extend ActiveSupport::Concern
  include ListFilter

  class_methods do
    def from_params(params, cars:)
      car_id = params.to_h.with_indifferent_access[:car].to_s.presence&.to_i
      super(params).with(car: cars.find { it.id == car_id })
    end
  end

  def active? = car.present? || super

  def apply(scope) = super(car ? scope.where(car:) : scope)

  def to_params = { car: car&.id }.compact.merge(super)

  # The filter with another car or without one
  def with_car(car) = with(car:)
  def without_car = with(car: nil)
end
