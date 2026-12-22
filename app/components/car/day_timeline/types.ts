// The data of the day of a car (see Car::DayTimeline::ChartData). All times
// are milliseconds.
export interface DayData {
  from: number;
  to: number;
  today: boolean;
  zone: string;
  // The titles of the two lanes. The guest has no drives.
  charging: string;
  driving?: string;
  // [time, percent, known], known for the line from the point to the next one
  soc?: SocPoint[];
  // The same with the steps of the readings, for the tooltip
  socReadings?: SocPoint[];
  events: DayEvent[];
}

export type SocPoint = [number, number, number];

// The text above a bar, like "17 kWh", and the one below it, like a town. `general` takes the place of all towns if they have no room.
export interface Badge {
  amount: number;
  unit: string;
  detail?: string;
  general?: string;
}

// See Car::DayTimeline::Event
export interface DayEvent {
  kind: 'drive' | 'charge' | 'plugged';
  from: number;
  to: number;
  // The times within a charge in which the car did not charge
  pauses: [number, number][];
  title: string;
  lines: string[];
  parts: [string, string][];
  notes: string[];
  badge?: Badge;
  estimated: boolean;
  // The address with the name of a goal that has none yet, and the lines for
  // it, with :place in the place of the name
  goal?: { url: string; lines: string[] };
}
