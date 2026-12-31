# frozen_string_literal: true

require "spec_helper"

using(Module.new do
  unless Time.now.respond_to?(:to_fs)
    refine Time do
      alias_method :to_fs, :to_s
    end
  end
end)

describe StoreAttribute do
  after do
    User.delete_all
  end

  let(:date) { Date.new(2019, 7, 17) }
  let(:default_date) { User::DEFAULT_DATE }
  let(:dynamic_date) { User::TODAY_DATE }
  let(:time) { DateTime.new(2015, 2, 14, 17, 0, 0) }
  let(:time_str) { "2015-02-14 17:00" }

  context "jsonb" do
    it "typecasts on build" do
      jamie = User.new(
        active: "true",
        salary: 3.1999,
        birthday: "2000-01-01"
      )
      expect(jamie).to be_active
      expect(jamie.salary).to eq 3
      expect(jamie.birthday).to eq Date.new(2000, 1, 1)
      expect(jamie.jparams["birthday"]).to eq Date.new(2000, 1, 1)
      expect(jamie.jparams["active"]).to eq true
    end

    it "typecasts on reload" do
      jamie = User.create!(jparams: {"active" => "1", "birthday" => "01/01/2000", "salary" => "3.14"})
      jamie = User.find(jamie.id)

      expect(jamie).to be_active
      expect(jamie.salary).to eq 3
      expect(jamie.birthday).to eq Date.new(2000, 1, 1)
      expect(jamie.jparams["birthday"]).to eq Date.new(2000, 1, 1)
      expect(jamie.jparams["active"]).to eq true
    end

    it "works with accessors" do
      john = User.new
      john.active = 1

      expect(john).to be_active
      expect(john.jparams["active"]).to eq true

      john.jparams = {active: "true", salary: "123.123", birthday: "01/01/2012"}
      expect(john).to be_active
      expect(john.birthday).to eq Date.new(2012, 1, 1)
      expect(john.salary).to eq 123

      john.save!

      ron = RawUser.find(john.id)
      expect(ron.jparams["active"]).to eq true
      expect(ron.jparams["birthday"]).to eq "2012-01-01"
      expect(ron.jparams["salary"]).to eq 123
    end

    it "re-typecast old data" do
      jamie = User.create!
      User.update_all(
        "jparams = '{" \
          '"active":"1",' \
          '"salary":"12.02"' \
        "}'::jsonb"
      )

      jamie = User.find(jamie.id)
      expect(jamie).to be_active
      expect(jamie.salary).to eq 12

      jamie.salary = 13

      jamie.save!

      ron = RawUser.find(jamie.id)
      expect(ron.jparams["active"]).to eq true
      expect(ron.jparams["salary"]).to eq 13
    end

    it "typecasts on update" do
      jamie = User.new(
        active: false,
        salary: 3.1999,
        birthday: "2000-01-01"
      )
      expect(jamie).not_to be_active
      expect(jamie.salary).to eq 3

      jamie.update!(active: "1", salary: "100")

      expect(jamie).to be_active
      expect(jamie.salary).to eq 100
    end

    it "typecasts inherited typed store attributes without defaults on reload" do
      subclass = Class.new(User) do
        store_attribute :jparams, :amount, :decimal, precision: 15, scale: 2
      end

      record = subclass.create!(jparams: {"amount" => "12345.67"})
      record.reload

      expect(record.amount).to eq BigDecimal("12345.67")
      expect(record.jparams["amount"]).to eq BigDecimal("12345.67")
    end

    it "typecasts typed store attributes without defaults on reload" do
      klass = Class.new(ActiveRecord::Base) do
        self.table_name = "users"

        store_attribute :jparams, :amount, :decimal, precision: 15, scale: 2
      end

      record = klass.create!(jparams: {"amount" => "12345.67"})
      record.reload

      expect(record.amount).to eq BigDecimal("12345.67")
      expect(record.jparams["amount"]).to eq BigDecimal("12345.67")
    end
  end

  context "custom types" do
    it "typecasts on build" do
      user = User.new(price: "$1")
      expect(user.price).to eq 100
    end

    it "typecasts on reload" do
      jamie = User.create!(custom: {price: "$12"})
      expect(jamie.reload.price).to eq 1200

      jamie = User.find(jamie.id)

      expect(jamie.price).to eq 1200
    end
  end

  context "store subtype" do
    it "typecasts on build" do
      user = User.new(inner_json: {x: 1})
      expect(user.inner_json).to eq("x" => 1)
    end

    it "typecasts on update" do
      user = User.new
      user.update!(inner_json: {x: 1})
      expect(user.inner_json).to eq("x" => 1)

      expect(user.reload.inner_json).to eq("x" => 1)
    end

    it "typecasts on reload" do
      jamie = User.create!(inner_json: {x: 1})
      jamie = User.find(jamie.id)
      expect(jamie.inner_json).to eq("x" => 1)
    end
  end

  context "default option" do
    it "should init the field after an object is created" do
      jamie = User.new
      expect(jamie.static_date).to eq(default_date)
    end

    it "should not affect explicit initialization" do
      jamie = User.new(static_date: date)
      expect(jamie.static_date).to eq(date)
    end

    it "should not affect explicit nil initialization" do
      jamie = User.new(static_date: nil)
      expect(jamie.static_date).to be_nil
    end

    it "should handle a static value" do
      jamie = User.create!
      jamie = User.find(jamie.id)
      expect(jamie.static_date).to eq(default_date)
    end

    it "should handle a lambda" do
      jamie = User.create!
      jamie = User.find(jamie.id)
      expect(jamie.dynamic_date).to eq(dynamic_date)
    end

    it "should handle nil" do
      jamie = User.create!
      jamie = User.find(jamie.id)
      expect(jamie.empty_date).to be_nil
    end

    it "should not mark as dirty" do
      jamie = User.create!
      jamie.static_date
      expect(jamie.changes).to eq({})
    end

    it "should only include changed accessors" do
      jamie = User.create!
      jamie.static_date
      jamie.visible = true
      jamie.active = true
      expect(jamie.changes).to eq({"jdata" => [{}, {"visible" => true}], "jparams" => [{}, {"active" => true}]})
    end

    it "should return defaults for missing attributes" do
      jamie = User.create!(jparams: {})
      expect(jamie.static_date).to eq(default_date)
      expect(jamie.dynamic_date).to eq(dynamic_date)
    end

    it "should not return defaults for missing attributes when configured", :aggregate_failures do
      klass = Class.new(User) do
        self.store_attribute_unset_values_fallback_to_default = false

        # We must redeclare at least a single attribute to associate it with the new class
        store_attribute :jparams, :static_date, :date, default: User::DEFAULT_DATE
      end

      subklass = Class.new(klass) do
        store_attribute :jparams, :non_default, :string, default: "no"
      end

      subsubklass = Class.new(subklass) do
        self.store_attribute_unset_values_fallback_to_default = true

        store_attribute :jparams, :non_default, :string, default: "no"
      end

      jamie = User.new(jparams: {})
      jamie.save!

      jamie = User.find(jamie.id)
      expect(jamie.static_date).to eq(default_date)
      expect(jamie.dynamic_date).to eq(dynamic_date)

      subjamie = subklass.find(jamie.id)
      expect(subjamie.static_date).to be_nil
      expect(subjamie.dynamic_date).to be_nil
      expect(subjamie.non_default).to be_nil

      subsubjamie = subsubklass.find(jamie.id)
      expect(subsubjamie.static_date).to eq(default_date)
      expect(subsubjamie.dynamic_date).to eq(dynamic_date)
      expect(subsubjamie.non_default).to eq "no"
    end

    it "should support defaults without types" do
      jamie = User.create!
      expect(jamie.tags).to eq([])

      jamie.tags << "rails"

      jamie.save!

      expect(jamie.reload.tags).to eq(["rails"])
    end

    it "casts a raw default through the declared type" do
      klass = Class.new(User) do
        store_attribute :jparams, :due_at, :date, default: "2026-05-25"
        store_attribute :jparams, :renews_at, :date, default: -> { "2026-06-01" }
      end

      jamie = klass.new(jparams: {})
      expect(jamie.due_at).to eq(Date.new(2026, 5, 25))
      expect(jamie.due_at).to be_a(Date)
      expect(jamie.renews_at).to eq(Date.new(2026, 6, 1))
      expect(jamie.renews_at).to be_a(Date)
    end

    it "returns defaults when the store column is NULL in the database" do
      klass = Class.new(User) do
        store_attribute :extra, :plan, :string, default: "free"
        store_attribute :extra, :renews_at, :date, default: User::DEFAULT_DATE
      end

      jamie = User.create!
      RawUser.where(id: jamie.id).update_all(extra: nil)

      loaded = klass.find(jamie.id)
      expect(loaded.plan).to eq("free")
      expect(loaded.renews_at).to eq(default_date)
      expect(loaded.extra).to be_nil
      expect(loaded.changed).to be_empty
    end

    it "doesn't share a mutable default between records", :aggregate_failures do
      klass = Class.new(User) do
        store_attribute :extra, :colors, :json, default: ["red"]
      end

      first, second = Array.new(2) { User.create! }
      RawUser.where(id: [first.id, second.id]).update_all(extra: {})

      loaded = klass.find(first.id)
      loaded.colors << "green"
      expect(loaded).to be_changed
      loaded.save!

      expect(klass.find(first.id).colors).to eq(%w[red green])
      expect(klass.find(second.id).colors).to eq(%w[red])
    end

    it "doesn't share a mutable default between assigned stores" do
      klass = Class.new(User) do
        store_attribute :extra, :colors, ActiveRecord::Type::Value.new, default: ["red"]
      end

      klass.new(extra: {}).colors << "green"
      expect(klass.new(extra: {}).colors).to eq(%w[red])
    end

    it "returns defaults when the store is explicitly set to nil" do
      klass = Class.new(User) do
        store_attribute :extra, :plan, :string, default: "free"
      end

      jamie = klass.new(extra: nil)
      expect(jamie.plan).to eq("free")
    end

    it "returns defaults for other keys after writing to a NULL store column" do
      klass = Class.new(User) do
        store_attribute :extra, :plan, :string, default: "free"
        store_attribute :extra, :seats, :integer, default: 5
      end

      jamie = User.create!
      RawUser.where(id: jamie.id).update_all(extra: nil)

      loaded = klass.find(jamie.id)
      loaded.plan = "pro"

      expect(loaded.plan).to eq("pro")
      expect(loaded.seats).to eq(5)

      loaded.save!
      expect(klass.find(jamie.id)).to have_attributes(plan: "pro", seats: 5)
    end

    it "persists a write made while the store column is NULL" do
      klass = Class.new(User) do
        store_attribute :extra, :plan, :string, default: "free"
      end

      jamie = User.create!
      RawUser.where(id: jamie.id).update_all(extra: nil)

      loaded = klass.find(jamie.id)
      loaded.plan = "pro"
      loaded.save!

      expect(klass.find(jamie.id).plan).to eq("pro")
    end
  end

  context "prefix/suffix" do
    it "should accept prefix and suffix options for stores" do
      jamie = User.create!(json_active_value: "t", json_birthday_value: "2019-06-26")
      jamie = User.find(jamie.id)

      expect(jamie.json_active_value).to eql(true)
      expect(jamie.json_active_value?).to eql(true)
      expect(jamie.json_birthday_value).to eq(Time.local(2019, 6, 26).to_date)

      jamie.json_active_value = false

      expect(jamie.json_active_value_changed?).to eql(true)

      jamie.save!

      expect(jamie.saved_change_to_json_active_value).to eq([true, false])
    end

    it "should accept prefix and suffix options when defining accessors through stores directly" do
      jamie = User.create!

      expect(jamie.details_age_years).to eq(nil)

      jamie.details_age_years = 30

      expect(jamie.details_age_years).to eql(30)

      jamie.save!

      expect(jamie.saved_change_to_details_age_years).to eq([nil, 30])
    end

    it "should use the store name in predicate methods for prefix: true and suffix: true" do
      klass = Class.new(User) do
        store_attribute :extra, :admin, :boolean, prefix: true
        store_attribute :extra, :banned, :boolean, suffix: true
      end

      user = klass.new(extra_admin: "1", banned_extra: "0")

      expect(user.extra_admin?).to eql(true)
      expect(user.banned_extra?).to eql(false)
    end

    it "should preserve prefix/suffix for store_accessor without types" do
      jamie = User.create!(jparams: {version: "x"})

      expect(jamie.pre_version_suf).to eq("x")
    end
  end

  context "attributes" do
    it "should register all store_attributes as attributes" do
      expect(UserWithAttributes.attribute_types).to include(
        "active" => an_instance_of(ActiveModel::Type::Boolean),
        "salary" => an_instance_of(ActiveModel::Type::Integer),
        "hours" => an_instance_of(ActiveRecord::Type::Integer),
        "birthday" => an_instance_of(ActiveRecord::ConnectionAdapters::PostgreSQL::OID::Date),
        "inner_json" => an_instance_of(ActiveRecord::Type::Json),
        "price" => an_instance_of(MoneyType)
      )
    end
  end

  context "dirty tracking" do
    let(:user) { User.create! }
    let(:now) { Time.now.utc }

    before do
      user.price = "$ 123"
      user.visible = false
      user.login_at = now.to_fs(:db)
    end

    it "should report changes" do
      expect(user.price_changed?).to be true
      expect(user.price_change).to eq [nil, 12300]
      expect(user.price_was).to eq nil

      expect(user.visible_changed?).to be true
      expect(user.visible_change).to eq [nil, false]
      expect(user.visible_was).to eq nil

      expect(user.login_at_changed?).to be true
      expect(user.login_at_change[0]).to be_nil
      expect(user.login_at_change[1].to_i).to eq now.to_i
      expect(user.login_at_was).to eq nil

      expect(user.changes["jdata"]).to eq [{}, {"login_at" => now.to_fs(:db), "visible" => false}]
    end

    it "should report saved changes" do
      user.save!

      expect(user.saved_change_to_price?).to be true
      expect(user.saved_change_to_price).to eq [nil, 12300]
      expect(user.price_before_last_save).to eq nil

      expect(user.saved_change_to_visible?).to be true
      expect(user.saved_change_to_visible).to eq [nil, false]
      expect(user.visible_before_last_save).to eq nil
    end

    it "should only report on changed accessors" do
      user.active = true
      expect(user.changes["jparams"]).to eq([{}, {"active" => true}])
      expect(user.static_date_changed?).to be false
    end

    it "works with reload" do
      user.active = true
      expect(user.changes["jparams"]).to eq([{}, {"active" => true}])
      user.save!

      user.reload
      user.static_date = Date.today + 2.days

      expect(user.static_date_changed?).to be true
      expect(user.active_changed?).to be false
    end

    it "should not modify stores" do
      user.price = 99.0
      expect(user.changes["custom"]).to eq([{}, {"price" => 99}])
      user.save!

      user.reload
      user.custom_date = Date.today + 2.days

      expect(user.custom_date_changed?).to be true
      expect(user.price_changed?).to be false
      user.save!

      expect(user.reload.price).to be 99
    end

    it "should not include empty changes" do
      reloaded_user = User.take
      reloaded_user.inspect

      expect(reloaded_user.changes).to eq({})
      expect(reloaded_user.changed_attributes).to eq({})
      expect(reloaded_user.changed?).to be false
    end

    # https://github.com/palkan/store_attribute/issues/19
    it "without defaults" do
      user = UserWithoutDefaults.new
      user.birthday = "2019-06-26"

      expect(user.birthday_changed?).to eq true
    end

    it "with defaults for missing attributes" do
      jamie = User.create!(jparams: {})

      expect(jamie.changes).to eq({})
    end

    it "with defaults for missing attributes when configured" do
      klass = Class.new(User) do
        self.store_attribute_unset_values_fallback_to_default = true

        # re-assing type object
        store_accessor :jparams, :version, active: :boolean, salary: :integer
      end

      jamie = klass.create!(jparams: {})

      expect(jamie.changes).to eq({})
    end

    it "works if store attribute column is set to nil" do
      user.save!
      user.jdata = nil

      expect(user.visible_changed?).to be true
      expect(user.login_at_changed?).to be true
    end
  end

  context "original store implementation" do
    it "doesn't break original store when no accessors passed" do
      dummy_class = Class.new(ActiveRecord::Base) do
        self.table_name = "users"

        store :custom, coder: JSON
      end

      dummy = dummy_class.new(custom: {key: "text"})

      expect(dummy.custom).to eq({"key" => "text"})
    end
  end

  context "with concerns" do
    let(:concern) do
      # https://github.com/palkan/store_attribute/pull/24#issuecomment-999833947
      Module.new do
        extend ActiveSupport::Concern

        included do
          store_accessor :extra, beginning_of_week: :integer

          include(Module.new do
            def beginning_of_week
              super || 6
            end
          end)
        end
      end
    end

    let(:raw_klass) do
      Class.new(RawUser).tap do |kl|
        kl.include concern

        kl.store_attribute :jparams, :some_flag, :boolean, default: true
      end
    end

    let(:klass) do
      Class.new(User).tap do |kl|
        kl.store_attribute_unset_values_fallback_to_default = false

        kl.store_attribute :jparams, :some_flag, :boolean, default: true
        # Use this attribute to compare the behaviour of store vs regular attributes default values
        kl.attribute :name, :string, default: "john"

        kl.include concern
      end
    end

    specify do
      user = klass.new
      expect(user.beginning_of_week).to eq 6
      expect(user.some_flag).to eq(true)
      user.save!

      user = klass.find(user.id)
      expect(user).to have_attributes(
        beginning_of_week: 6,
        some_flag: true
      )

      ruser = raw_klass.new(beginning_of_week: "4")

      expect(ruser.beginning_of_week).to eq 4
      expect(ruser.some_flag).to eq(true)
      ruser.save!

      ruser = raw_klass.find(ruser.id)
      expect(ruser).to have_attributes(
        beginning_of_week: 4,
        some_flag: true
      )
    end

    specify "defaults persistence" do
      user = klass.new
      expect(user.some_flag).to eq(true)
      expect(user.name).to eq("john")
      user.save!

      user = RawUser.find(user.id)
      # Defaults persist
      expect(user).to have_attributes(
        name: "john",
        jparams: a_hash_including("some_flag" => true)
      )
    end

    specify "defaults inheritance vs persistence" do
      user = User.create!
      expect(user.jparams).not_to be_empty

      user = klass.find(user.id)
      user.name

      expect(user).to have_attributes(
        name: nil,
        some_flag: nil
      )
    end

    specify "defaults vs user input" do
      user = klass.create!(jparams: {some_flag: false})
      user = RawUser.find(user.id)

      # When store is set explicitly by user,
      # no defaults are populated
      expect(user.jparams).to eq(
        "some_flag" => false
      )

      user = klass.create!(some_flag: false)
      user = RawUser.find(user.id)

      expect(user.jparams.keys).to include("some_flag", "static_date", "dynamic_date")

      # But if fallback is enabled, it must populate defaults
      subklass = Class.new(klass) do
        self.store_attribute_unset_values_fallback_to_default = true

        # We must redeclare at least a single attribute to associate it with the new class
        store_attribute :jparams, :static_date, :date, default: User::DEFAULT_DATE
      end

      jamie = subklass.new(jparams: {})
      expect(jamie.static_date).to eq(default_date)
    end

    specify "double encoding" do
      user = klass.create!(inner_json: %w[kis kis])

      user = klass.find(user.id)
      expect(user).to have_attributes(
        inner_json: %w[kis kis]
      )

      # Parent class should also be able to decode the attribute
      pre_user = User.find(user.id)
      expect(pre_user).to have_attributes(
        inner_json: %w[kis kis]
      )
    end
  end

  context "with validations" do
    let(:dummy_class) do
      Class.new(ActiveRecord::Base) do
        self.table_name = "users"

        store_accessor :jparams, :required_key
        store_attribute :jparams, :required_key, :string, default: "value"

        validates :jparams, :required_key, presence: true
      end
    end

    it "defaults are considered in validations" do
      expect(dummy_class.new).to be_valid
    end
  end

  context "when column is not present in the table" do
    let(:dummy_class) do
      Class.new(ActiveRecord::Base) do
        self.table_name = "users"

        store_attribute :missing, :cat, :string
      end
    end

    specify do
      expect(dummy_class.new).to be_valid
    end
  end
end
