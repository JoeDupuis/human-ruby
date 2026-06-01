module HumanRuby
  module MTurkHit
    NS = "http://mechanicalturk.amazonaws.com/AWSMechanicalTurkDataSchemas/2011-11-11/HTMLQuestion.xsd"

    def self.question(edit_url:, title:, instructions:)
      <<~XML
        <?xml version="1.0" encoding="UTF-8"?>
        <HTMLQuestion xmlns="#{NS}">
          <HTMLContent><![CDATA[#{content(edit_url: edit_url, title: title, instructions: instructions)}]]></HTMLContent>
          <FrameHeight>0</FrameHeight>
        </HTMLQuestion>
      XML
    end

    def self.content(edit_url:, title:, instructions:)
      <<~HTML
        <!DOCTYPE html>
        <script src="https://assets.crowd.aws/crowd-html-elements.js"></script>
        <crowd-form>
          <h2>#{escape(title)}</h2>
          <p>#{escape(instructions)}</p>
          <p><b>Accept the HIT before you open the sheet.</b> Editing it from the preview can collide with the worker who accepts.</p>
          <p><a href="#{escape(edit_url)}" target="_blank" rel="noopener">Open the spreadsheet ↗</a></p>
          <p>Work through the steps in the sheet. When the sheet tells you to <b>STOP</b>, return here and submit.</p>
          <p style="font-size:20px;font-weight:bold;margin-top:24px;">Were you able to complete the run?</p>
          <label style="display:block;font-size:19px;font-weight:bold;color:#15803d;background:#f0fdf4;border:3px solid #15803d;border-radius:10px;padding:14px;margin-bottom:12px;cursor:pointer;">
            <input type="radio" name="outcome" value="done"> ✅ Yes, successfully
          </label>
          <label style="display:block;font-size:19px;font-weight:bold;color:#b91c1c;background:#fef2f2;border:3px solid #b91c1c;border-radius:10px;padding:14px;cursor:pointer;">
            <input type="radio" name="outcome" value="stuck"> ⚠️ No, I hit a problem
          </label>
          <p style="font-size:26px;font-weight:bold;text-align:center;color:#111;background:#fef9c3;border:2px dashed #ca8a04;border-radius:10px;padding:16px;margin:20px 0;">YOU WILL STILL BE PAID</p>
          <crowd-text-area name="comment" label="If you hit a problem, what went wrong? (optional)" rows="3"></crowd-text-area>
        </crowd-form>
      HTML
    end

    def self.escape(str)
      str.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;").gsub('"', "&quot;")
    end
  end
end
