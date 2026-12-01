require "./spec_helper"

module ActionController::BodyParser
  describe ActionController::BodyParser do
    it "parses url-encoded form fields separately from the query" do
      headers = HTTP::Headers{"Content-Type" => "application/x-www-form-urlencoded"}
      body = "home=Cosby&home=what&favorite+flavor=flies"
      request = HTTP::Request.new("POST", "/?home=test", headers, body)

      files, form_data = ActionController::BodyParser.extract_form_data(request, "application/x-www-form-urlencoded")
      form_data = form_data.as(URI::Params)
      params = request.query_params

      params["home"].should eq("test")
      params.fetch_all("home").should eq(["test"])
      form_data.fetch_all("home").should eq(["Cosby", "what"])

      params["favorite flavor"]?.should be_nil
      form_data["favorite flavor"].should eq("flies")

      files.should be(nil)
    end

    it "separates multipart form fields, query parameters, and file uploads" do
      headers = HTTP::Headers{"Content-Type" => "multipart/form-data; boundary=AaB03x"}
      body = <<-BODY
        --AaB03x
        Content-Disposition: form-data; name="submit-name"

        Larry
        --AaB03x
        Content-Disposition: form-data; name="files"; filename="file1.txt"
        Content-Type: text/plain

        ... contents of file1.txt ...
        --AaB03x--
        BODY

      body = body.gsub("\n", "\r\n")

      request = HTTP::Request.new("POST", "/?submit-name=test", headers, body)
      files, form_data = ActionController::BodyParser.extract_form_data(request, "multipart/form-data")

      params = request.query_params
      params["submit-name"].should eq("test")
      params.fetch_all("submit-name").should eq(["test"])
      form_data.try(&.fetch_all("submit-name")).should eq(["Larry"])

      file = files.as(Hash(String, Array(FileUpload)))["files"][0]
      file.filename.should eq("file1.txt")

      file.body.gets_to_end.should eq("... contents of file1.txt ...")
    end

    it "parses nested multipart file uploads" do
      headers = HTTP::Headers{"Content-Type" => "multipart/form-data; boundary=AaB03x"}
      body = <<-BODY
        --AaB03x
        Content-Disposition: form-data; name="submit-name"

        Larry
        --AaB03x
        Content-Disposition: form-data; name="files"
        Content-Type: multipart/mixed; boundary=BbC04y

        --BbC04y
        Content-Disposition: file; filename="file1.txt"
        Content-Type: text/plain

        ... contents of file1.txt ...
        --BbC04y
        Content-Disposition: file; filename="file2.gif"
        Content-Type: image/gif
        Content-Transfer-Encoding: binary

        ... contents of file2.gif ...
        --BbC04y--
        --AaB03x--
        BODY

      body = body.gsub("\n", "\r\n")

      request = HTTP::Request.new("POST", "/?submit-name=test", headers, body)
      files, form_data = ActionController::BodyParser.extract_form_data(request, "multipart/form-data")

      params = request.query_params
      params["submit-name"].should eq("test")
      params.fetch_all("submit-name").should eq(["test"])
      form_data.try(&.fetch_all("submit-name")).should eq(["Larry"])

      files = files.as(Hash(String, Array(FileUpload)))
      file = files["files"][0]
      file.filename.should eq("file1.txt")
      file.body.to_s.should eq("... contents of file1.txt ...")

      file = files["files"][1]
      file.filename.should eq("file2.gif")
      file.body.to_s.should eq("... contents of file2.gif ...")
    end
  end
end
