require "rails/test_helper"

class EngineTest < ActiveSupport::TestCase
  test "loads as a Radiant extension" do
    assert_includes Rails.application.railties.map(&:class), RadiantReader::Engine
    assert_includes Radiant::Extension.extensions, RadiantReader::Engine
    assert_equal "Reader", RadiantReader::Engine.extension_name
    assert_equal RadiantReader::VERSION, RadiantReader::Engine.version
  end

  test "keeps the old table names" do
    assert_equal "groups", RadiantReader::Group.table_name
    assert_equal "memberships", RadiantReader::Membership.table_name
    assert_equal "permissions", RadiantReader::Permission.table_name
  end

  test "creates the reader tables" do
    %w[readers groups memberships permissions messages message_readers reader_message_deliveries].each do |table|
      assert ActiveRecord::Base.connection.table_exists?(table), "#{table} is missing"
    end
  end
end
