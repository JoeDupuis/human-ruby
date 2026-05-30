module HumanRuby
  module MTurkHit
    NS = "http://mechanicalturk.amazonaws.com/AWSMechanicalTurkDataSchemas/2011-11-11/HTMLQuestion.xsd".freeze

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
          <p><a href="#{escape(edit_url)}" target="_blank" rel="noopener">Open the spreadsheet ↗</a></p>
          <p>Work through the steps in the sheet. When the sheet tells you to <b>STOP</b>, return here and submit.</p>
          <crowd-input name="confirm" label="Type DONE once you've reached a STOP point in the sheet" required></crowd-input>
        </crowd-form>
      HTML
    end

    def self.escape(str)
      str.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;").gsub('"', "&quot;")
    end
  end
end
