describe 'Settings' do
  include ActiveSupport::Testing::TimeHelpers

  let(:installation_date) { Rails.configuration.x.installation_date }

  context 'when no admin user is logged in' do
    it 'shows 403 error when trying to access prices page' do
      visit '/settings/prices'
      expect(page).to have_text('ForbiddenError')
    end
  end

  context 'when admin user is logged in' do
    before do
      login_as_admin
    end

    context 'when visiting the settings of the PV system' do
      before { visit '/settings/plant' }

      it 'shows the save button disabled initially' do
        expect(page).to have_button('Speichern', disabled: true)
      end

      it 'enables the save button when form is changed' do
        find_field('setting_plant_name').send_keys('x')
        expect(page).to have_button('Änderungen verwerfen')
        expect(page).to have_button('Speichern', disabled: false)
      end

      it 'disables the save button when change is reverted' do
        find_field('setting_plant_name').send_keys('x')
        expect(page).to have_button('Speichern', disabled: false)

        find_field('setting_plant_name').send_keys(:backspace)
        expect(page).to have_button('Speichern', disabled: true)
      end

      it 'discards the changes' do
        find_field('setting_plant_name').send_keys('x')
        click_on 'Änderungen verwerfen'

        expect(page).to have_button('Speichern', disabled: true)
        expect(page).to have_field('setting_plant_name', with: '')
      end

      it 'asks before a link leaves the changes behind' do
        find_field('setting_plant_name').send_keys('x')

        message = dismiss_confirm_dialog { first('#primary-nav-desktop a').click }
        expect(message).to eq('Änderungen verwerfen?')
        expect(page).to have_field('setting_plant_name', with: 'x')

        accept_confirm_dialog { first('#primary-nav-desktop a').click }
        expect(page).to have_no_field('setting_plant_name')
      end

      it 'does not ask after a save' do
        find_field('setting_plant_name').send_keys('x')
        click_on 'Speichern'
        expect(page).to have_text('Gespeichert')

        first('#primary-nav-desktop a').click
        expect(page).to have_no_field('setting_plant_name')
      ensure
        Setting.plant_name = nil
      end
    end

    context 'when MCP can be toggled (sponsor)' do
      before { allow(ApplicationPolicy).to receive(:mcp?).and_return(true) }

      # System specs run without transactions, so both the direct assignment
      # below and the form submits leak the enabled flag into the shared DB.
      after do
        Setting.mcp_enabled = false
        Setting.mcp_raw_data = false
        Setting.mcp_locations = false
        Setting.mcp_write = false
      end

      let(:endpoint_label) do
        I18n.t('settings.ai_access.endpoint', locale: :de)
      end
      let(:save_button) { I18n.t('ui.save', locale: :de) }
      let(:success_message) { I18n.t('crud.success', locale: :de) }

      context 'when MCP is already enabled' do
        before do
          Setting.mcp_enabled = true
          visit '/settings/ai_access'
        end

        it 'shows the MCP endpoint linking to the info page' do
          expect(page).to have_text(endpoint_label)
          expect(page).to have_link(href: %r{/mcp\z})
        end

        it 'hides the endpoint after disabling and saving' do
          uncheck 'setting_mcp_enabled'
          click_on save_button

          expect(page).to have_text(success_message)
          expect(page).to have_no_text(endpoint_label)
        end

        it 'hides the parts while MCP is unchecked, and brings them back unchecked' do
          check 'setting_mcp_raw_data'
          check 'setting_mcp_locations'

          uncheck 'setting_mcp_enabled'
          expect(page).to have_no_field('setting_mcp_raw_data')
          expect(page).to have_no_field('setting_mcp_locations')

          check 'setting_mcp_enabled'
          expect(page).to have_unchecked_field('setting_mcp_raw_data')
          expect(page).to have_unchecked_field('setting_mcp_locations')
        end
      end

      context 'when MCP is disabled' do
        before { visit '/settings/ai_access' }

        it 'shows the parts once MCP is checked, before saving' do
          expect(page).to have_no_field('setting_mcp_raw_data')
          expect(page).to have_no_field('setting_mcp_locations')

          check 'setting_mcp_enabled'
          check 'setting_mcp_raw_data'
          check 'setting_mcp_locations'
          check 'setting_mcp_write'
          click_on save_button

          expect(page).to have_text(success_message)
          expect(page).to have_checked_field('setting_mcp_raw_data')
          expect(page).to have_checked_field('setting_mcp_locations')
          expect(page).to have_checked_field('setting_mcp_write')
        end

        it 'shows the endpoint after enabling and saving' do
          expect(page).to have_no_text(endpoint_label)

          check 'setting_mcp_enabled'
          click_on save_button

          expect(page).to have_text(success_message)
          expect(page).to have_text(endpoint_label)
          expect(page).to have_link(href: %r{/mcp\z})
        end
      end
    end

    context 'when visiting prices settings' do
      before { visit '/settings/prices' }

      it 'can list prices' do
        expect(page).to have_current_path('/settings/prices/electricity')

        within '#list' do
          expect(page).to have_text(I18n.l(installation_date, locale: :de))
          expect(page).to have_text('0,2545 €')
        end

        click_on 'Einspeisung'
        expect(page).to have_current_path('/settings/prices/feed_in')
        within '#list' do
          expect(page).to have_text(I18n.l(installation_date, locale: :de))
          expect(page).to have_text('0,0832 €')
        end
      end

      it 'offers no delete for the last price' do
        expect(page).to have_link('Neuer Strompreis')
        expect(page).to have_no_button('Löschen')

        within('#list') { click_on I18n.l(installation_date, locale: :de) }
        within('dialog') { expect(page).to have_no_button('Löschen') }
      end

      it 'can create and delete a price' do
        click_link 'Neuer Strompreis'

        # Fill out the form, save and check if the price is listed
        fill_in 'price_starts_at', with: '2023-01-01'
        fill_in 'price_amount_per_kwh', with: '0.1234'
        fill_in 'price_note', with: 'Das ist ein Test'
        within('dialog') { click_on 'Speichern' }
        within '#list' do
          expect(page).to have_text('01.01.2023')
          expect(page).to have_text('0,1234 €')
          expect(page).to have_text('Das ist ein Test')
        end

        # Edit the price from a click on its row and try to save with empty price value
        within('#list') { find('div', exact_text: 'Das ist ein Test').click }
        fill_in 'price_amount_per_kwh', with: ''
        within('dialog') { click_on 'Speichern' }
        expect(page).to have_text('muss ausgefüllt werden')

        # Change the price value and check if the price is updated
        fill_in 'price_amount_per_kwh', with: '0.5678'
        within('dialog') { click_on 'Speichern' }
        within '#list' do
          expect(page).to have_text('0,5678 €')
        end

        # Delete the price from the edit form and check it is gone
        within '#list' do
          expect(page).to have_no_button('Löschen')
        end
        within('#list') { click_on '01.01.2023' }
        within('dialog') { accept_confirm_dialog { click_on 'Löschen' } }
        within '#list' do
          expect(page).to have_no_text('01.01.2023')
        end
      end
    end
  end
end
