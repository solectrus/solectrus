# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_30_100000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  # Custom types defined in this database.
  # Note that some types may not work with other database engines. Be careful if changing database.
  create_enum "aggregation_enum", ["sum", "max", "min", "avg", "last", "sum_tier2", "sum_tier3", "sum_grid_fee_tier2", "sum_grid_fee_tier3", "sum_dynamic", "sum_feed_in_dynamic"]
  create_enum "field_enum", ["battery_charging_power", "battery_charging_power_grid", "battery_discharging_power", "battery_soc", "car_battery_soc_1", "case_temp", "grid_export_power", "grid_import_power", "heatpump_power", "heatpump_power_grid", "house_power", "house_power_grid", "inverter_power", "inverter_power_forecast", "wallbox_power", "wallbox_power_grid", "custom_power_01", "custom_power_02", "custom_power_03", "custom_power_04", "custom_power_05", "custom_power_06", "custom_power_07", "custom_power_08", "custom_power_09", "custom_power_10", "custom_power_01_grid", "custom_power_02_grid", "custom_power_03_grid", "custom_power_04_grid", "custom_power_05_grid", "custom_power_06_grid", "custom_power_07_grid", "custom_power_08_grid", "custom_power_09_grid", "custom_power_10_grid", "custom_power_11", "custom_power_12", "custom_power_13", "custom_power_14", "custom_power_15", "custom_power_16", "custom_power_17", "custom_power_18", "custom_power_19", "custom_power_20", "custom_power_11_grid", "custom_power_12_grid", "custom_power_13_grid", "custom_power_14_grid", "custom_power_15_grid", "custom_power_16_grid", "custom_power_17_grid", "custom_power_18_grid", "custom_power_19_grid", "custom_power_20_grid", "inverter_power_1", "inverter_power_2", "inverter_power_3", "inverter_power_4", "inverter_power_5", "heatpump_heating_power", "outdoor_temp", "heatpump_tank_temp", "car_odometer_1", "car_max_range_1", "battery_discharging_power_grid", "car_battery_soc_2", "car_battery_soc_3", "car_battery_soc_4", "car_battery_soc_5", "car_odometer_2", "car_odometer_3", "car_odometer_4", "car_odometer_5", "car_max_range_2", "car_max_range_3", "car_max_range_4", "car_max_range_5", "car_range_1", "car_range_2", "car_range_3", "car_range_4", "car_range_5", "car_battery_soc"]

  create_table "bonuses", force: :cascade do |t|
    t.string "category", null: false
    t.integer "car_id"
    t.date "period_start", null: false
    t.date "period_end", null: false
    t.decimal "amount", precision: 10, scale: 2, null: false
    t.string "note"
    t.string "origin", default: "user", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["car_id"], name: "index_bonuses_on_car_id"
    t.check_constraint "amount > 0::numeric", name: "bonuses_amount"
    t.check_constraint "car_id IS NULL OR category::text = 'car'::text", name: "bonuses_car"
    t.check_constraint "period_end >= period_start", name: "bonuses_period"
  end

  create_table "cars", id: :integer, default: nil, force: :cascade do |t|
    t.string "name"
    t.date "active_from", null: false
    t.date "active_until"
    t.string "color"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "short_name", null: false
    t.decimal "battery_kwh", precision: 5, scale: 1
    t.string "fuel_type"
    t.decimal "fuel_consumption", precision: 4, scale: 1
    t.decimal "combustion_tax", precision: 8, scale: 2
    t.check_constraint "active_until IS NULL OR active_until >= active_from", name: "cars_period_order"
    t.check_constraint "battery_kwh IS NULL OR battery_kwh > 0::numeric", name: "cars_battery_kwh"
    t.check_constraint "combustion_tax IS NULL OR combustion_tax >= 0::numeric", name: "cars_combustion_tax"
    t.check_constraint "fuel_consumption IS NULL OR fuel_consumption > 0::numeric", name: "cars_fuel_consumption"
  end

  create_table "cash_flows", force: :cascade do |t|
    t.date "date", null: false
    t.decimal "amount", precision: 10, scale: 2, null: false
    t.string "note", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "category", null: false
    t.string "origin", default: "user", null: false
    t.string "reference"
    t.index ["date"], name: "index_cash_flows_on_date"
    t.index ["reference"], name: "index_cash_flows_on_reference", unique: true, where: "(reference IS NOT NULL)"
  end

  create_table "charging_sessions", force: :cascade do |t|
    t.string "kind", null: false
    t.datetime "started_at", null: false
    t.decimal "kwh", precision: 10, scale: 3
    t.decimal "cost", precision: 10, scale: 2
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "note"
    t.string "evse_id"
    t.string "power_type"
    t.datetime "ended_at"
    t.string "provider"
    t.string "address"
    t.integer "car_id"
    t.boolean "guest", default: false, null: false
    t.decimal "kwh_grid", precision: 10, scale: 3
    t.decimal "cost_grid", precision: 10, scale: 2
    t.boolean "assigned_manually", default: false, null: false
    t.boolean "dismissed", default: false, null: false
    t.decimal "soc_from", precision: 4, scale: 1
    t.decimal "soc_to", precision: 4, scale: 1
    t.float "latitude"
    t.float "longitude"
    t.string "origin", null: false
    t.jsonb "kwh_tiers", default: {}, null: false
    t.jsonb "kwh_grid_tiers", default: {}, null: false
    t.boolean "address_not_found", default: false, null: false
    t.index ["car_id", "started_at"], name: "index_charging_sessions_on_car_id_and_started_at"
    t.index ["kind", "started_at"], name: "index_charging_sessions_on_kind_and_started_at"
    t.index ["started_at"], name: "index_charging_sessions_on_wallbox_start", unique: true, where: "(((kind)::text = 'wallbox'::text) AND ((origin)::text = 'detection'::text))"
    t.check_constraint "(origin::text <> ALL (ARRAY['user'::character varying, 'mcp'::character varying]::text[])) OR kind::text = 'offsite'::text AND assigned_manually", name: "charging_sessions_user"
    t.check_constraint "(soc_from IS NULL OR soc_from >= 0::numeric AND soc_from <= 100::numeric) AND (soc_to IS NULL OR soc_to >= 0::numeric AND soc_to <= 100::numeric)", name: "charging_sessions_soc"
    t.check_constraint "NOT dismissed OR kind::text = 'offsite'::text AND assigned_manually", name: "charging_sessions_dismissed"
    t.check_constraint "NOT guest OR kind::text = 'wallbox'::text AND car_id IS NULL", name: "charging_sessions_guest"
    t.check_constraint "assigned_manually OR NOT guest", name: "charging_sessions_assigned_manually"
    t.check_constraint "ended_at IS NULL OR ended_at >= started_at", name: "charging_sessions_period_order"
    t.check_constraint "kind::text <> 'offsite'::text OR car_id IS NOT NULL", name: "charging_sessions_offsite_car"
    t.check_constraint "kind::text <> 'wallbox'::text OR ended_at IS NOT NULL", name: "charging_sessions_wallbox_end"
    t.check_constraint "kwh > 0::numeric", name: "charging_sessions_kwh"
    t.check_constraint "kwh IS NOT NULL OR kind::text = 'offsite'::text AND (NOT assigned_manually OR dismissed)", name: "charging_sessions_kwh_present"
    t.check_constraint "kwh_grid IS NULL OR kwh_grid >= 0::numeric AND kwh_grid <= kwh", name: "charging_sessions_kwh_grid"
  end

  create_table "notifications", force: :cascade do |t|
    t.string "title", null: false
    t.text "body", null: false
    t.datetime "published_at", null: false
    t.datetime "read_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["id"], name: "index_notifications_on_unread", where: "(read_at IS NULL)"
    t.index ["published_at"], name: "index_notifications_on_published_at"
  end

  create_table "payments", force: :cascade do |t|
    t.string "type", null: false
    t.integer "car_id"
    t.string "category", null: false
    t.date "date", null: false
    t.decimal "amount", precision: 10, scale: 2, null: false
    t.string "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "origin", default: "user", null: false
    t.string "reference"
    t.index ["car_id"], name: "index_payments_on_car_id"
    t.index ["type", "date"], name: "index_payments_on_type_and_date"
    t.index ["type", "reference"], name: "index_payments_on_type_and_reference", unique: true, where: "(reference IS NOT NULL)"
    t.check_constraint "amount <> 0::numeric", name: "payments_amount"
    t.check_constraint "type::text <> 'Car::Payment'::text OR car_id IS NOT NULL", name: "payments_car"
  end

  create_table "place_visits", force: :cascade do |t|
    t.date "date", null: false
    t.integer "car_id", null: false
    t.bigint "place_id", null: false
    t.datetime "started_at", null: false
    t.datetime "ended_at", null: false
    t.virtual "seconds", type: :integer, as: "(EXTRACT(epoch FROM (ended_at - started_at)))::integer", stored: true
    t.index ["car_id", "started_at"], name: "index_place_visits_on_car_id_and_started_at", unique: true
    t.index ["date"], name: "index_place_visits_on_date"
    t.index ["place_id", "started_at"], name: "index_place_visits_on_place_id_and_started_at"
  end

  create_table "places", force: :cascade do |t|
    t.float "latitude", null: false
    t.float "longitude", null: false
    t.string "name"
    t.jsonb "geocoding"
    t.datetime "geocoded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "labels", default: [], null: false, array: true
    t.index "(1)", name: "index_places_on_home", unique: true, where: "('home'::text = ANY ((labels)::text[]))"
  end

  create_table "prices", force: :cascade do |t|
    t.string "name", null: false
    t.date "starts_at", null: false
    t.decimal "value", precision: 8, scale: 5
    t.string "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "amount_per_month", precision: 8, scale: 2
    t.string "origin", default: "user", null: false
    t.decimal "tier_amounts", precision: 8, scale: 5, default: [], null: false, array: true
    t.string "tier_labels", default: [], null: false, array: true
    t.jsonb "tier_windows", default: [], null: false
    t.string "holidays", default: [], null: false, array: true
    t.jsonb "season_amounts", default: {}, null: false
    t.boolean "dynamic", default: false, null: false
    t.decimal "spot_factor", precision: 6, scale: 4, default: "1.0", null: false
    t.decimal "spot_surcharge", precision: 8, scale: 5, default: "0.0", null: false
    t.integer "spot_sensor", default: 0, null: false
    t.decimal "reduction_per_year", precision: 8, scale: 2
    t.index ["name", "starts_at"], name: "index_prices_on_name_and_starts_at", unique: true
  end

  create_table "settings", force: :cascade do |t|
    t.string "var", null: false
    t.text "value"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["var"], name: "index_settings_on_var", unique: true
  end

  create_table "summaries", primary_key: "date", id: :date, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["updated_at"], name: "index_summaries_on_updated_at"
  end

  create_table "summary_values", primary_key: ["date", "aggregation", "field"], force: :cascade do |t|
    t.date "date", null: false
    t.enum "field", null: false, enum_type: "field_enum"
    t.enum "aggregation", null: false, enum_type: "aggregation_enum"
    t.float "value", null: false
    t.index ["field", "aggregation", "date"], name: "index_summary_values_on_field_and_aggregation_and_date"
  end

  add_foreign_key "bonuses", "cars"
  add_foreign_key "charging_sessions", "cars", name: "charging_sessions_car_id_fkey"
  add_foreign_key "payments", "cars"
  add_foreign_key "place_visits", "cars"
  add_foreign_key "place_visits", "places", on_delete: :cascade
  add_foreign_key "summary_values", "summaries", column: "date", primary_key: "date", on_delete: :cascade
end
