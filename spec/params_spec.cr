require "spec"
require "../src/action-controller/params"

private def combined_params(form : URI::Params?, query : URI::Params) : ActionController::Params
  router = LuckyRouter::Matcher(Symbol).new
  router.add("GET", "/:id/:path_only", :show)
  bindings = {% if LuckyRouter.has_constant?(:CompiledParams) %}
               router.compile.match!("GET", "/path/from-path").params
             {% else %}
               router.match!("GET", "/path/from-path").params
             {% end %}
  ActionController::Params.new(bindings, form, query)
end

describe ActionController::Params do
  it "looks up the first value using path, form, and query precedence" do
    form = URI::Params.parse("id=form&form_only=first&form_only=second&blank=")
    query = URI::Params.parse("id=query&form_only=query&query_only=last&blank=query")
    params = combined_params(form, query)

    params["id"].should eq("path")
    params["path_only"]?.should eq("from-path")
    params["form_only"].should eq("first")
    params["query_only"].should eq("last")
    params["blank"]?.should eq("")
    params["missing"]?.should be_nil
    expect_raises(KeyError, %(Missing param name: "missing")) { params["missing"] }
    params.fetch("id") { raise "fallback should only run for missing keys" }.should eq("path")
    params.fetch("missing", 42).should eq(42)
    params.fetch("missing") { |name| name }.should eq("missing")
    params.has_key?("blank").should be_true
    params.has_key?("missing").should be_false
  end

  it "enumerates every value in source order and returns independent copies" do
    form = URI::Params.parse("id=form+one&id=&id=form+three")
    query = URI::Params.parse("id=query+one&id=query+two")
    params = combined_params(form, query)

    values = ["path", "form one", "", "form three", "query one", "query two"]
    params.fetch_all("id").should eq(values)
    params.fetch_all("missing").should be_empty
    params.to_a.should eq([{"path_only", "from-path"}, {"id", "path"}] + values[1..].map { |value| {"id", value} })
    params.to_s(space_to_plus: false).should eq("path_only=from-path&id=path&id=form%20one&id=&id=form%20three&id=query%20one&id=query%20two")
    URI::Params.parse(params.to_s).fetch_all("id").should eq(values)

    params.fetch_all("id").clear
    copy = params.to_uri_params
    copy["id"] = "changed"
    params.fetch_all("id").should eq(values)
    form.fetch_all("id").should eq(["form one", "", "form three"])
    query.fetch_all("id").should eq(["query one", "query two"])
  end

  it "reads query values when form data is absent" do
    params = combined_params(nil, URI::Params.parse("term=one&term=two"))
    params.form_data.should be_nil
    params["term"]?.should eq("one")
    params.fetch_all("term").should eq(["one", "two"])
    params.empty?.should be_false
  end
end
