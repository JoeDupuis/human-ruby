module HumanRuby
  module MTurkHit
    NS = "http://mechanicalturk.amazonaws.com/AWSMechanicalTurkDataSchemas/2011-11-11/HTMLQuestion.xsd"

    # Intro video — the HIT page's own "watch this first" clip: a short tour
    # that helps a worker decide whether to take the task. Distinct from the
    # workbook Overview's main instruction video (TUTORIAL_LINKS["intro"] in
    # lib/spreadsheet_generator.py). Placeholder until recorded — swap for the
    # real YouTube link before posting.
    VIDEO_URL = "https://www.youtube.com/watch?v=REPLACE_INTRO".freeze

    # Full-run demo — a real run executed start to finish (~10 min) so a worker
    # can see what a complete run looks like. NOT an instruction video; workers
    # aren't expected to watch all of it.
    DEMO_URL = "https://youtu.be/hSaJCwFRyjw".freeze

    # Literal token left in the copy when no per-run estimate is supplied. The
    # HIT generator computes the real minutes and passes estimated_minutes:.
    ESTIMATED_MINUTES = "{{ESTIMATED_MINUTES}}".freeze

    def self.question(edit_url:, title:, video_url: VIDEO_URL, demo_url: DEMO_URL,
                      estimated_minutes: ESTIMATED_MINUTES)
      <<~XML
        <?xml version="1.0" encoding="UTF-8"?>
        <HTMLQuestion xmlns="#{NS}">
          <HTMLContent><![CDATA[#{content(edit_url: edit_url, title: title, video_url: video_url,
                                          demo_url: demo_url, estimated_minutes: estimated_minutes)}]]></HTMLContent>
          <FrameHeight>0</FrameHeight>
        </HTMLQuestion>
      XML
    end

    # Worker-facing HIT body. The prose is the "Warm Host" copy chosen from the
    # instruction-writing contest (see docs/hit_description.md) — keep Joé's
    # honest first-person voice and every factual promise (pay fairness, "paid
    # even on a snag"). The structure is baked here so the copy has one home;
    # only edit_url / title / video_url vary per run.
    def self.content(edit_url:, title:, video_url: VIDEO_URL, demo_url: DEMO_URL,
                     estimated_minutes: ESTIMATED_MINUTES)
      <<~HTML
        <!DOCTYPE html>
        <script src="https://assets.crowd.aws/crowd-html-elements.js"></script>
        <crowd-form>
          <h2>#{escape(title)}</h2>
          <p>Hi, I'm Joé. This is for a conference talk where real people run a computer program by hand — you're standing in for the computer. No coding, no special skills.</p>

          <p style="font-size:16px;line-height:1.6;">A spreadsheet gives you steps; you execute them one at a time. They're simple — for example: "Copy cell A into cell B" (copy, paste) or "Delete cell A" (select it, press Delete on your keyboard). You'll get detailed instructions and a how-to video once you accept.</p>

          <p style="font-size:18px;margin:16px 0;"><a href="#{escape(video_url)}" target="_blank" rel="noopener"><b>▶ Watch this first — Intro video</b></a> — gives you a quick tour so you can decide if you want to take this task.</p>

          <p style="font-size:15px;line-height:1.6;color:#444;margin:8px 0 16px;">Want to see the whole thing first? Here's a <a href="#{escape(demo_url)}" target="_blank" rel="noopener"><b>full run demo (~10 min) ↗</b></a> — a real run executed start to finish. It's <b>not</b> an instruction video and you don't need to watch all of it; it just shows what a complete run looks like. To learn how to do the task, watch the intro video above or read the written instructions.</p>

          <p style="font-size:16px;line-height:1.6;">Expect to spend about <b>#{escape(estimated_minutes)} minutes</b> on this HIT, including reading the instructions. It's priced so a first-timer who watches the intro video and goes slowly still clears minimum wage — if you're quick with keyboard shortcuts (copy, paste, undo), you'll do quite a bit better. If copy-paste shortcuts are a struggle for you, this HIT probably isn't worth your time, and it's fine to skip it.</p>

          <p><b>How it works</b></p>
          <ol style="font-size:16px;line-height:1.6;">
            <li><b>Accept the HIT</b> — the spreadsheet link unlocks once you do.</li>
            <li>Open the spreadsheet and read the instructions, then execute the steps one at a time.</li>
            <li>When the sheet says you're done, come back here and submit.</li>
          </ol>

          <p id="hr-sheet"><a href="#{escape(edit_url)}" target="_blank" rel="noopener">Open the spreadsheet ↗</a></p>
          <p id="hr-preview" style="display:none;font-weight:bold;color:#b45309;background:#fffbeb;border:2px dashed #d97706;border-radius:10px;padding:14px;">Accept the HIT to unlock the spreadsheet link — editing from a preview can collide with the worker who accepts.</p>
          <script>
            (function () {
              var a = new URLSearchParams(window.location.search).get("assignmentId");
              if (!a || a === "ASSIGNMENT_ID_NOT_AVAILABLE") {
                document.getElementById("hr-sheet").style.display = "none";
                document.getElementById("hr-preview").style.display = "block";
              }
            })();
          </script>

          <p style="font-size:20px;font-weight:bold;margin-top:24px;">Were you able to complete the run?</p>
          <label style="display:block;font-size:19px;font-weight:bold;color:#15803d;background:#f0fdf4;border:3px solid #15803d;border-radius:10px;padding:14px;margin-bottom:12px;cursor:pointer;">
            <input type="radio" name="outcome" value="done" required> ✅ Yes, successfully
          </label>
          <label style="display:block;font-size:19px;font-weight:bold;color:#b91c1c;background:#fef2f2;border:3px solid #b91c1c;border-radius:10px;padding:14px;cursor:pointer;">
            <input type="radio" name="outcome" value="stuck" required> ⚠️ No, I hit a problem
          </label>
          <p style="font-size:18px;line-height:1.6;text-align:center;color:#111;background:#fef9c3;border:2px dashed #ca8a04;border-radius:10px;padding:16px;margin:20px 0;">Either way, <b>you will still be paid</b>. If the instructions failed you, that's my bug to fix — tell me what went wrong in the box below so I can fix it for the next run. All I ask is an honest attempt.</p>
          <crowd-text-area name="comment" label="If something broke, what went wrong? (optional — one line helps me fix it)" rows="3"></crowd-text-area>
        </crowd-form>
      HTML
    end

    def self.escape(str)
      str.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;").gsub('"', "&quot;")
    end
  end
end
