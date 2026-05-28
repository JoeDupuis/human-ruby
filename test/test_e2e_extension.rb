require_relative "e2e/harness"

# End-to-end tests for the extension subsystem (registered host-Ruby
# capabilities dispatched via the pause/resume bridge). Same harness as
# test_e2e_run.rb — CLI runs in one process, the dumb executor walks the
# xlsx in another — but kept separate because extensions are their own
# growing subsystem (registry, -r loading, the stock lib/extensions dir,
# the Crash error path). Mirrors how the watcher tests split stdin vs
# extension.
#
# OPT-IN via E2E_RUN=1. Slow (~18s per case from soffice cold start).
# Must run UNSANDBOXED inside devenv shell — see test/e2e/harness.rb.
class TestE2EExtension < E2ERunTest
  # File.read exercises the full registered-extension round trip:
  #   * Executor walks step 3 → Exit_code = "extension".
  #   * Probe flips to "PAUSED" and the executor waits.
  #   * Watcher reads the latest (kind, args) row, dispatches to the
  #     File.read handler from lib/extensions/file.rb, writes the file's
  #     contents into the next Extension_response cell, clears Exit_code.
  #   * Probe re-resolves; the dynamic error gate (step 4) renders as
  #     "No extension error — continue ↓" since Extension_error stays blank.
  #   * Step 5 reads INDEX(Extension_response, COUNTA(Extension_kind)) into
  #     R[a], puts emits it.
  # If any of those legs is broken — render_extension numbering, the
  # frame-changing skip in vm_generator, the response writer, the
  # response-read formula — this catches it.
  def test_file_read_extension_returns_file_contents
    require "tempfile"
    tmp = Tempfile.new(["ext_e2e", ".txt"])
    tmp.write("hello from extension")
    tmp.close
    begin
      assert_program(
        source: "puts File.read(#{tmp.path.inspect})\n",
        stdout: ["hello from extension"],
        max_steps: 200,
      )
    ensure
      tmp.unlink
    end
  end
end
