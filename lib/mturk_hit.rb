module HumanRuby
  module MTurkHit
    NS = "http://mechanicalturk.amazonaws.com/AWSMechanicalTurkDataSchemas/2011-11-11/HTMLQuestion.xsd"

    # Placeholder for the instruction video — swap for the real YouTube link
    # before posting. Must match the workbook Overview's intro clip
    # (TUTORIAL_LINKS["intro"] in lib/spreadsheet_generator.py).
    VIDEO_URL = "https://www.youtube.com/watch?v=REPLACE_INTRO".freeze

    def self.question(edit_url:, title:, video_url: VIDEO_URL)
      <<~XML
        <?xml version="1.0" encoding="UTF-8"?>
        <HTMLQuestion xmlns="#{NS}">
          <HTMLContent><![CDATA[#{content(edit_url: edit_url, title: title, video_url: video_url)}]]></HTMLContent>
          <FrameHeight>0</FrameHeight>
        </HTMLQuestion>
      XML
    end

    # Worker-facing HIT body. The prose is the "Warm Host" copy chosen from the
    # instruction-writing contest (see docs/hit_description.md) — keep Joé's
    # honest first-person voice and every factual promise (pay fairness, "paid
    # even on a snag"). The structure is baked here so the copy has one home;
    # only edit_url / title / video_url vary per run.
    def self.content(edit_url:, title:, video_url: VIDEO_URL)
      <<~HTML
        <!DOCTYPE html>
        <script src="https://assets.crowd.aws/crowd-html-elements.js"></script>
        <crowd-form>
          <h2>#{escape(title)}</h2>
          <p>Hi, I'm Joé. This is for a conference talk where I have real people run a computer program by hand — you're standing in for the computer. No coding, no special skills, and I worked hard to keep the steps simple.</p>

          <p style="font-size:18px;margin:16px 0;"><a href="#{escape(video_url)}" target="_blank" rel="noopener"><b>▶ Watch this first — instruction video</b></a> — it shows exactly how the task works.</p>

          <p><b>How it works</b></p>
          <ol style="font-size:16px;line-height:1.6;">
            <li><b>Accept the HIT</b> before you open the sheet — editing it from the preview can collide with the worker who accepts.</li>
            <li>Open the spreadsheet and work the steps one at a time. Its Overview page shows you the loop — the video above walks you through it.</li>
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

          <p>I've priced these to respect your time: a first-timer watching the video and going slow still clears minimum wage. Go faster or do a repeat and you'll earn a good bit more.</p>

          <p style="font-size:20px;font-weight:bold;margin-top:24px;">Were you able to complete the run?</p>
          <label style="display:block;font-size:19px;font-weight:bold;color:#15803d;background:#f0fdf4;border:3px solid #15803d;border-radius:10px;padding:14px;margin-bottom:12px;cursor:pointer;">
            <input type="radio" name="outcome" value="done"> ✅ Yes, successfully
          </label>
          <label style="display:block;font-size:19px;font-weight:bold;color:#b91c1c;background:#fef2f2;border:3px solid #b91c1c;border-radius:10px;padding:14px;cursor:pointer;">
            <input type="radio" name="outcome" value="stuck"> ⚠️ No, I hit a problem
          </label>
          <p style="font-size:26px;font-weight:bold;text-align:center;color:#111;background:#fef9c3;border:2px dashed #ca8a04;border-radius:10px;padding:16px;margin:20px 0;">Either way, YOU WILL STILL BE PAID — a snag is on me, not you.</p>
          <crowd-text-area name="comment" label="If something broke, what went wrong? (optional — one line helps me fix it)" rows="3"></crowd-text-area>
        </crowd-form>
      HTML
    end

    def self.escape(str)
      str.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;").gsub('"', "&quot;")
    end
  end
end
