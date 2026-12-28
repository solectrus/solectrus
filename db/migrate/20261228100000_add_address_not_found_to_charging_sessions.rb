# Whether Nominatim did not find the address of an offsite session. Its
# position is then the one of the car and not of the address (see
# ChargingSession::Location).
class AddAddressNotFoundToChargingSessions < ActiveRecord::Migration[8.1]
  def change
    add_column :charging_sessions, :address_not_found, :boolean, null: false, default: false
  end
end
