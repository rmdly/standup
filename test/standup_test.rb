# frozen_string_literal: true

require 'minitest/autorun'
require 'open3'
require 'tmpdir'
require 'fileutils'
require 'date'

# Every test runs the real script against a throwaway worklog, so nothing here
# can touch ~/worklog.md.
class StandupTest < Minitest::Test
  BIN = File.expand_path('../bin/standup', __dir__)

  def setup
    @dir = Dir.mktmpdir
    @log = File.join(@dir, 'worklog.md')
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def standup(*)
    Open3.capture3({ 'WORKLOG' => @log, 'NO_COLOR' => '1' }, RbConfig.ruby, BIN, *)
  end

  def worklog = File.exist?(@log) ? File.read(@log) : ''

  def today_heading = Date.today.strftime('%Y-%m-%d %a')

  def seed(contents) = File.write(@log, contents)

  # --- adding ---

  def test_adding_a_task_writes_an_open_entry
    out, _, status = standup('fix the login bug')

    assert_predicate status, :success?
    assert_match(/added/, out)
    assert_includes worklog, '- [ ] fix the login bug'
    assert_includes worklog, "## #{today_heading}"
  end

  def test_note_logs_something_already_done
    standup('note', 'fixed a typo')

    assert_includes worklog, '- [x] fixed a typo'
  end

  def test_add_lets_you_start_with_a_command_word
    standup('add', 'note the meeting time')

    assert_includes worklog, '- [ ] note the meeting time'
  end

  def test_adding_nothing_is_refused
    _, err, status = standup('add')

    refute_predicate status, :success?
    assert_match(/nothing to add/, err)
  end

  def test_several_tasks_land_under_one_heading
    standup('first task')
    standup('second task')

    assert_equal 1, worklog.scan("## #{today_heading}").length
    assert_includes worklog, '- [ ] first task'
    assert_includes worklog, '- [ ] second task'
  end

  # --- the board ---

  def test_status_numbers_the_board
    standup('first task')
    standup('second task')
    out, = standup

    assert_match(/1\s+-\s+first task/, out)
    assert_match(/2\s+-\s+second task/, out)
    assert_match(/0 done today, 2 still open/, out)
  end

  def test_status_is_friendly_when_there_is_nothing
    out, _, status = standup

    assert_predicate status, :success?
    assert_match(/nothing yet/, out)
  end

  def test_open_items_from_earlier_days_carry_over
    seed(<<~LOG)
      # Worklog

      ## 2026-01-01 Thu

      - [ ] an old unfinished thing
      - [x] an old finished thing
    LOG

    out, = standup

    assert_match(/an old unfinished thing/, out)
    assert_match(/open since/, out)
    refute_match(/an old finished thing/, out)
  end

  # --- marking ---

  def test_marking_an_item_done
    standup('fix the login bug')
    out, = standup('d', '1')

    assert_match(/done/, out)
    assert_includes worklog, '- [x] fix the login bug'
  end

  def test_dropping_an_item
    standup('a task i regret')
    out, = standup('drop', '1')

    assert_match(/dropped/, out)
    assert_includes worklog, '- [-] a task i regret'
  end

  def test_marking_several_at_once
    standup('one')
    standup('two')
    standup('d', '1', '2')

    assert_includes worklog, '- [x] one'
    assert_includes worklog, '- [x] two'
  end

  def test_marking_something_already_done_says_so
    standup('one')
    standup('d', '1')
    out, = standup('d', '1')

    assert_match(/already/, out)
  end

  def test_a_number_that_is_not_on_the_board_is_skipped
    standup('one')
    _, err, = standup('d', '9')

    assert_match(/no such item/, err)
  end

  def test_marking_without_a_number_explains_itself
    standup('one')
    _, err, status = standup('d')

    refute_predicate status, :success?
    assert_match(/usage/, err)
  end

  # --- reporting ---

  def test_report_lists_what_was_done_on_recent_days
    yesterday = (Date.today - 1).strftime('%Y-%m-%d %a')
    seed(<<~LOG)
      # Worklog

      ## #{yesterday}

      - [x] shipped the thing
      - [ ] still going on this one
    LOG

    out, = standup('report')

    assert_match(/Standup/, out)
    assert_match(/shipped the thing/, out)
    assert_match(/Still open/, out)
    assert_match(/still going on this one/, out)
  end

  def test_report_says_when_there_is_nothing_to_report
    out, = standup('report')

    assert_match(/Nothing logged/, out)
  end

  def test_log_shows_history
    standup('a thing')
    out, = standup('log')

    assert_match(/a thing/, out)
  end

  def test_log_of_an_empty_worklog_is_refused
    _, err, status = standup('log')

    refute_predicate status, :success?
    assert_match(/empty/, err)
  end

  # --- odds and ends ---

  def test_aliases_reach_the_same_commands
    standup('one')

    assert_match(/Standup/, standup('r').first)
    assert_match(/Standup/, standup('s').first)

    standup('n', 'noted after the fact')
    assert_includes worklog, '- [x] noted after the fact'
  end

  def test_help_lists_the_commands
    out, _, status = standup('--help')

    assert_predicate status, :success?
    assert_match(/a work log/, out)
    assert_match(/report/, out)
    assert_match(/#{Regexp.escape(@log)}/, out)
  end

  def test_no_colour_output_has_no_escape_codes
    standup('one')
    out, = standup

    refute_match(/\e\[/, out)
  end

  def test_the_worklog_stays_valid_markdown
    standup('one')
    standup('d', '1')
    standup('note', 'two')

    assert_match(/\A# Worklog\n/, worklog)
    assert_equal worklog, "#{worklog.rstrip}\n", 'exactly one trailing newline'
  end
end
