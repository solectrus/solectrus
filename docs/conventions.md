# Code Conventions

## Frontend

### Stimulus Controllers

All controllers use **TypeScript** (`.ts` files), not JavaScript:

```typescript
import { Controller } from '@hotwired/stimulus';

export default class extends Controller {
  static targets = ['menu'] as const;
  declare readonly menuTarget: HTMLElement;
}
```

### ViewComponent

UI components live in `app/components/` with Ruby class + Slim template. The
directory is the name, the files inside are always `component.rb` and
`component.html.slim`:

```ruby
# app/components/ui/button/component.rb
class Ui::Button::Component < ViewComponent::Base
  def initialize(variant: :primary)
    @variant = variant
  end
end
```

Directories nest where a family of components belongs together, and the class
name follows:

```
app/components/nav/top/component.rb        # Nav::Top::Component
app/components/notification/badge/component.rb  # Notification::Badge::Component
```

A family is a domain, like the cars or the amortization, and often has the
name of its model. The name of a member leaves out the name of the family:
`Car::List`, not `CarList` or `Car::CarList`.

A component that another app could use as it is, like a button or a dialog,
lives in `app/components/ui/` and in the namespace `Ui::`. A component that
knows SOLECTRUS stays outside it. `docs/ui.md` lists the `Ui::` components.
A part moves to `Ui::` when two features need it and it has no rule of the
domain. A feature component then maps its domain to the `Ui::` part, like
`CashFlow::CategoryPill` to `Ui::Badge`. The Lookbook page Building a
component lists what a new `Ui::` component brings: a spec, a preview and a
line in `docs/ui.md`.

A module that the components of one family share lives in the directory of
the family, like `ChartDropdown::Logic`. `app/components/concerns/` holds
the modules that several families share, like `TimeRangeText`.

### Views, components and helpers

A view or a partial belongs to a controller action. The view renders the page
of the action. A partial is a part of such a page:

- The `_form` partial of the `new` and `edit` views, and its sections.
  `FormPageResponse` renders it again when a record does not save.
- The `_sub_nav` partial, which fills the header of the pages of a controller
  through `content_for`.
- A partial that several formats of one action share, like `errors/_message`.

The layouts keep their own partials in `app/views/layouts/`.

Everything else is a ViewComponent: a list, a row, a cell, a chip. A Turbo
Stream renders the component directly, not a partial around it:

```ruby
turbo_stream.update('list', Price::List::Component.new(prices:, name:))
```

When two components show the same text, a module in `app/components/concerns/`
holds it, like `ChargingSession::Texts`. Such a module reads the record from a
method of the component, like `charging_session`.

A helper in `app/helpers/` is for code that many views and components use: the
`icon`, the form builder, the paths of the sensors and the theme. A helper also
gives a form partial its choices, like `car_options`. Code that only components
call must go into a component or a concern.

### Tailwind CSS in Slim

For classes with `@` (container queries), use attribute syntax:

```slim
/ Good
div class='text-body @c1:text-xl'
div class=['text-body', dynamic_class]

/ Avoid
.text-body.@c1:text-xl
```

### Design tokens

A token names the role of a color, a size or a corner, not its value. Each color token has a light and a dark value in `app/frontend/stylesheets/tokens.css`. Thus a class like `bg-fill` needs no `dark:` variant. The neutral tokens are all of slate. The sensors and the signals have their tokens in `app/frontend/stylesheets/sensor_colors.css`. Lookbook shows every token with its contrast in each theme and palette (`/lookbook/pages/colors`).

Grounds and text:

| Token                 | Role                                                                                            |
| --------------------- | ----------------------------------------------------------------------------------------------- |
| `page`                | The page of figures on a phone and the page card on the desktop                                 |
| `canvas`              | The gray page behind cards on a phone                                                           |
| `backdrop`            | Behind the page card of the desktop                                                             |
| `sidebar`             | The column of the pages beside the content on the desktop                                       |
| `surface`             | A card, a cell of a grouped list                                                                |
| `raised`              | A panel above the page: a menu, a dialog, a sheet, a tooltip                                    |
| `swatch-edge`         | The edge of the dot of a sensor color in a sheet: none in light mode, a light edge in dark mode |
| `field`, `field-line` | The ground and the border of a field of a form                                                  |
| `fill`                | A light fill on a card or a page: a pill, a chip, a round button                                |
| `tile`                | The solid ground of a tile: a figure with its label, a badge of the balance, a table of figures |
| `segment-frame`       | The frame around the segments of the balance, a step darker than a tile in light mode           |
| `fill-strong`         | The hover, the press or the selection of a fill or of a row                                     |
| `line`                | A separator, a border, the empty part of a meter or of a switch that is off                     |
| `fg`                  | The main text                                                                                   |
| `fg-secondary`        | A secondary text, like the label of a figure                                                    |
| `muted`               | Text of lower weight, like the subtitle of a cell                                               |
| `faint`               | The faintest text, like a dash without a value or a chevron                                     |
| `link`                | A text link                                                                                     |

Fills come with the text that stands on them:

| Token                                 | Role                                                                                                      |
| ------------------------------------- | --------------------------------------------------------------------------------------------------------- |
| `accent`, `on-accent`                 | The primary button, `accent-strong` for its hover                                                         |
| `selected`, `on-selected`             | The current chip or menu entry, with `selected-ring`                                                      |
| `attention`, `on-attention`           | The fill of a badge for something to review                                                               |
| `attention-strong`                    | The dot, the icon or the text of something to review                                                      |
| `banner`, `on-banner`                 | The band at the top of the page that asks for an action, a soft amber, muted in dark mode                 |
| `danger`, `on-danger`                 | The fill of a button that removes something, and the count of new entries                                 |
| `success`, `on-success`               | The solid fill of a good state, like an icon tile                                                         |
| `chrome`, `on-chrome`                 | The frame of the app, with `chrome-control` for a button and `chrome-current` for the current entry       |
| `chrome-action`, `on-chrome-action`   | A raised part on the frame, like the save button or the current tab on a phone                            |
| `chrome-pill`                         | The current tab of the sub navigation on a wide screen in landscape. A phone shows it as `chrome-action`. |
| `chrome-tab`                          | The pill of the current tab in the tab bar of a phone                                                     |
| `neutral`, `neutral-soft`             | A strong ground without a color of its own, like a consumer in the top 10 or the icon of a place          |
| `control-thumb`                       | The raised segment of a segmented control on its track of `fill`                                          |
| `control-track`, `control-track-edge` | The track of the segmented control in the head of a list and its edge: below the head in dark mode        |
| `tag-<hue>`                           | The hue of a category (`Ui::Badge`). The utility `ui-tag` derives its fill, text and ring.                |
| `sensor-*`, `on-sensor`               | A large area in a sensor color and the text on it. A segment picks dark or light text by the area itself. |

`focus` is the ring of the keyboard focus, `scrim` dims the page behind a dialog. Red, amber and green text take `signal-negative`, `signal-warning` and `signal-positive`, which light mode darkens and dark mode lightens to 4.5:1. A bar, an arc, a dot or a border in these colors takes `signal-negative-mark`, `signal-warning-mark` and `signal-positive-mark`, the color of the sensor.

A fill is translucent, like the system fill of iOS. It stands out the same on a card and on the page, and a badge on a row stays visible when the row has its hover.

The type scale names each size by its role: `text-title`, `text-title-2`, `text-headline`, `text-body` (the running text), `text-subhead`, `text-callout` (a hint, a button, a detail), `text-footnote`, `text-caption`, `text-micro` and `text-tab` (the name below an icon of the tab bar). Each size brings its line height, except `text-headline`, `text-subhead` and `text-tab`, which keep the line height around them. A size of Tailwind, like `text-sm` or `text-lg`, has no role, and the ratchet counts it (`off_scale_text`). A size in `em`, like the unit beside a value, is a ratio to the text around it. A `clamp()` size grows with its container. Both are allowed. Corners take `rounded-segment` (a segment inside the track of a control), `rounded-control` (a button, an input), `rounded-tile` (a tile, an icon tile) or `rounded-card` (a card, a list, a sheet). A small mark or the outline of a link keeps `rounded` or `rounded-sm`. The utility `ui-tile` builds a tile from them, `ui-segment-frame` the frame around the segments of the balance, `ui-card` a card on the gray page of a phone, and `ui-caption` the small label in capitals above a group or a figure. `ui-row-press` gives a row its hover, its press and its focus ring. `ui-list-card` makes a list a card of rows on a phone, and leaves the table of a wide screen on the page. `ui-list-head` is the head of its columns on a wide screen.

An icon alone that warns follows its meaning. A problem of the data, like a gap or an uncertain projection, takes `triangle-exclamation` in amber: `text-attention` on the colored bar, `text-signal-warning` or, in a hint, `text-attention-strong` on a light ground. A state to know or an action to take, like an update, takes `circle-exclamation`.

Amber is a small signal: a dot, a pill, an icon or the middle step of a scale from green to red. It is not the ground of a hint, and not the color of its text. Only the band at the top of the page has an amber ground (`banner`), because it must stand out. An offer, a note or the current entry takes the indigo of `selected` or `link`.

Use a token for every color and a size of the scale for every text. Do not write a color of the Tailwind palette, like `bg-gray-100`, and do not write a `dark:` variant. Do not write a corner like `rounded-lg`, and do not build a focus ring of your own: `focus-ring`, `focus-ring-inset` and `focus-ring-chrome` (on the colored bar) draw it. If another element draws the ring, like the row around a link, `focus-ring-elsewhere` removes the ring of the element itself. Outside `app/components/ui`, a part takes its look from a `Ui::` component: the ratchet counts each corner, ground and shadow there (`own_look`). A feature keeps the look of a picture of its own, like a chart, the balance, the timeline of a car or a calendar, in one place, and the count holds it. A pattern that a second feature needs moves to `Ui::`. A new role gets a new token, with its light and its dark value. `spec/design_system/styling_spec.rb` counts the classes and the values that bypass the tokens in each folder, also in `app/lib` and in the scripts. The counts go down. A count goes up only for a reason that the commit names, like a picture of its own in a new feature. It counts a color as a value too, like a hex color or `var(--color-slate-800)`, and a `.dark` block in CSS. Apart from `own_look`, the counts hold the definitions of the tokens, the colors of the map and of the charts, the large glyph of `Ui::Message` and the brightness of the logo in the side panel.

### Forms

`TailwindFormBuilder` is the `default_form_builder` of `ApplicationController`,
so every form is styled without naming a builder:

```slim
= form_with model: @record, url: some_path, method: :patch do |f|
  = f.group do
    = f.text_field :name, placeholder: '...'

  = f.group title: t('...') do
    = f.check_box :enabled, label: t('...'), hint: t('...')

  = f.actions do
    = f.submit t('...')
```

`group` takes an optional `title:` and a block of fields, not a field name. The
builder wraps label, hint and error message around each field, so a template
writes none of them. It offers `text_field`, `number_field`, `password_field`,
`date_field`, `select`, `check_box`, `group`, `actions` and `submit`.

### Questions before an action

`data-turbo-confirm` asks in the dialog of `Ui::ConfirmDialog::Component`, not in
the confirm of the browser. Start the text with a short question that names the
action. Put the result after it. The dialog shows the question in bold and the
rest below it. The text does not address the user. The cancel button says
"Abbrechen". Give
the confirm button "Yes" and the verb of the action with
`button:`, from the `confirm` namespace, like "Ja, löschen". If the
action removes something, add `destructive: true` to show the button in red.
`Ui::ConfirmDialog::Component.data` builds the attributes, and `delete_data` holds
the question before a delete:

```slim
= button_to path, method: :patch,
            form: { data: Ui::ConfirmDialog::Component.data(t('...'), button: t('confirm.dismiss'), destructive: true) }
```

## Testing

### RSpec Conventions

Always use **named subjects**:

```ruby
# Good
subject(:user) { build(:user) }
subject(:result) { service.call }

# Bad
subject { build(:user) }
```

Structure with describe/context/subject:

```ruby
describe User do
  subject(:user) { build(:user, email:) }

  describe '#valid?' do
    subject(:valid) { user.valid? }

    context 'when email is blank' do
      let(:email) { '' }
      it { is_expected.to be false }
    end
  end
end
```

### Playwright Helpers

From `spec/support/system.rb`:

- `travel_js(seconds)` - JavaScript time manipulation (the helper converts to milliseconds itself)
- `influx_seed(base_time:)` - writes PV, heat pump, car SOC and forecast data plus the matching summaries, in one batch
- `influx_purge` - drops that data and the summaries again
- `create_summary(date:, updated_at:, values:)` - one summary row without touching InfluxDB

From `spec/support/system_helpers.rb`:

- `accept_confirm_dialog { ... }` and `dismiss_confirm_dialog { ... }` - answer the question of `Ui::ConfirmDialog::Component` that the block raises, and return it

### Test Guidelines

- Write tests **before** implementation (TDD)
- Don't test private methods or trivial code
- Prefer real objects over mocks
- Use mocks only for external APIs or expensive operations

### Parallel Runs

`bin/ci` runs the specs on several processes at the same time. Each process gets its own Postgres database and its own InfluxDB bucket. Both carry the number that `parallel_tests` puts into `TEST_ENV_NUMBER`. A plain `bin/rspec` run gets no such number and keeps the `solectrus_test` database and the `my-bucket` bucket.

A spec must not depend on a name or a resource that all processes share:

- Read the bucket name from `Rails.configuration.x.influx.bucket`. Do not write `my-bucket` into a spec.
- Do not let one spec file depend on data that another spec file wrote. `parallel_tests` splits the files over the processes, and the two files can land in different processes.
- If a spec needs a port or a file path of its own, put `TEST_ENV_NUMBER` into the name.
