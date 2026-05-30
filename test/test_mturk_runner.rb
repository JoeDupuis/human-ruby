require "minitest/autorun"
require "stringio"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "mturk_runner"

class TestMTurkRunner < Minitest::Test
  Assignment = Struct.new(:assignment_id, :worker_id)

  class FakeGraph
    attr_reader :log
    def initialize
      @log = []
      @n = 0
      @tag = 0
    end

    def upload(_path, name, folder: nil)
      @log << [:upload, name, folder]
      "ITEM1"
    end

    def create_link(item)
      @n += 1
      @log << [:create_link, item]
      { url: "https://edit/#{@n}", permission_id: "perm#{@n}" }
    end

    def revoke(_item, perm)
      @log << [:revoke, perm]
      true
    end

    def content_tag(_item)
      @tag += 1
      "ctag-#{@tag}"
    end

    def download(_item, path) = path
    def update_content(_item, _path) = true
  end

  class FakeMTurk
    attr_reader :log
    def initialize
      @log = []
      @n = 0
    end

    def create_hit(**_kw)
      @n += 1
      @log << [:create_hit]
      "HIT#{@n}"
    end

    def submitted_assignment(hit)
      @log << [:submitted_assignment, hit]
      Assignment.new("A-#{hit}", "W1")
    end

    def approve(aid, **_kw)
      @log << [:approve, aid]
      true
    end

    def expire(hit)
      @log << [:expire, hit]
      true
    end
  end

  class NeverSubmitMTurk < FakeMTurk
    def submitted_assignment(_hit) = nil
  end

  class FakePause
    attr_reader :calls
    def initialize
      @calls = []
    end

    def write_stdin(_path, line)
      @calls << [:write_stdin, line]
      HumanRuby::PauseHandler::Result.new(ok: true, error: nil)
    end

    def dispatch_extension(kind, args)
      @calls << [:dispatch_extension, kind, args]
      ["resp", ""]
    end

    def write_extension(_path, resp, err)
      @calls << [:write_extension, resp, err]
      HumanRuby::PauseHandler::Result.new(ok: true, error: nil)
    end
  end

  def build(states, stdin: StringIO.new, out: StringIO.new, mturk: nil, reader: nil, **opts)
    @graph = FakeGraph.new
    @mturk = mturk || FakeMTurk.new
    @pause = FakePause.new
    @out = out
    r = reader || ->(_p) { states.shift }
    HumanRuby::MTurkRunner.new(
      "prog.xlsx", graph: @graph, mturk: @mturk, pause: @pause,
      reader: r, sleeper: ->(_s) {}, out: out, err: StringIO.new, stdin: stdin, **opts
    )
  end

  def ok(h) = h.merge("ok" => true)

  def test_extension_segment_then_done
    runner = build([
      ok("exit_code" => "extension", "extension" => { "kind" => "File.read", "args" => "/x" }, "stdout" => ["a"], "done" => false),
      ok("exit_code" => nil, "stdout" => ["a", "b"], "done" => true),
    ])
    assert_equal 0, runner.run
    assert_equal "a\nb\n", @out.string
    assert_equal 2, @mturk.log.count { |e| e.first == :create_hit }, "two segments -> two HITs"
    assert_equal 2, @mturk.log.count { |e| e.first == :approve }
    assert_equal 2, @graph.log.count { |e| e.first == :revoke }, "each segment's link revoked"
    assert_equal [[:dispatch_extension, "File.read", "/x"], [:write_extension, "resp", ""]], @pause.calls
  end

  def test_stdin_segment_then_explicit_exit
    runner = build([
      ok("exit_code" => "stdin", "stdout" => [], "done" => false),
      ok("exit_code" => "0", "stdout" => ["ok"], "done" => true),
    ], stdin: StringIO.new("hello\n"))
    assert_equal 0, runner.run
    assert_equal [[:write_stdin, "hello"]], @pause.calls
  end

  def test_explicit_nonzero_exit_code_propagates
    runner = build([ok("exit_code" => "7", "stdout" => [], "done" => true)])
    assert_equal 7, runner.run
    assert_equal 1, @mturk.log.count { |e| e.first == :create_hit }, "single segment"
  end

  def test_uploads_once_and_links_per_segment_and_writes_stdin
    runner = build([
      ok("exit_code" => "stdin", "stdout" => [], "done" => false),
      ok("exit_code" => nil, "stdout" => [], "done" => true),
    ], stdin: StringIO.new("x\n"))
    runner.run
    assert_equal 1, @graph.log.count { |e| e.first == :upload }
    assert_equal "human-ruby", @graph.log.find { |e| e.first == :upload }[2], "uploads into the folder"
    assert_equal 2, @graph.log.count { |e| e.first == :create_link }
    assert_equal [[:write_stdin, "x"]], @pause.calls, "the stdin line was actually written"
  end

  def test_unreadable_sheet_aborts_without_looping_paid_hits
    runner = build([], reader: ->(_p) { { "ok" => false, "error" => "BadZipFile" } })
    err = assert_raises(RuntimeError) { runner.run }
    assert_match(/could not read the worker's sheet/, err.message)
    assert_equal 1, @mturk.log.count { |e| e.first == :create_hit }, "must NOT post a second paid HIT on a bad read"
  end

  def test_stdin_eof_exits_cleanly
    runner = build([ok("exit_code" => "stdin", "stdout" => [], "done" => false)], stdin: StringIO.new(""))
    assert_equal 0, runner.run
    assert_equal 1, @mturk.log.count { |e| e.first == :create_hit }
    assert_empty @pause.calls, "EOF must not write a blank stdin line"
  end

  def test_await_submission_times_out_when_nobody_submits
    runner = build([ok("done" => true)], mturk: NeverSubmitMTurk.new, lifetime: 5, poll_interval: 1)
    err = assert_raises(RuntimeError) { runner.run }
    assert_match(/expired/, err.message)
  end
end
