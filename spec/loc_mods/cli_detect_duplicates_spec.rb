# frozen_string_literal: true

require "fileutils"
require "stringio"
require "tmpdir"

RSpec.describe LocMods::Cli do
  let(:dir) { Dir.mktmpdir("loc-mods-cli") }

  after { FileUtils.remove_entry(dir) }

  def write(name, identifiers: [], notes: [], url: "https://example.org/1")
    location = url ? "<location><url>#{url}</url></location>" : ""
    xml = <<~XML
      <?xml version="1.0" encoding="utf-8"?>
      <modsCollection xmlns="http://www.loc.gov/mods/v3">
        <mods version="3.7">
          <titleInfo><title>Same title</title></titleInfo>
          #{location}
          #{identifiers.map { |id| %(<identifier type="oclc">#{id}</identifier>) }.join("\n  ")}
          #{notes.map { |n| "<note>#{n}</note>" }.join("\n  ")}
        </mods>
      </modsCollection>
    XML
    path = File.join(dir, name)
    File.write(path, xml)
    path
  end

  def run_cli(*paths, color: "off")
    out = StringIO.new
    old = $stdout
    $stdout = out
    described_class.start(["detect-duplicates", "--color", color, *paths])
    out.string
  ensure
    $stdout = old
  end

  it "reports a duplicate set by URL with the similarity score" do
    a = write("a.xml", identifiers: %w[111 222])
    b = write("b.xml", identifiers: %w[111 222])

    expect(run_cli(a, b)).to include(
      "Duplicate set #1 found for URL: https://example.org/1",
      "Similarity score: 100%",
    )
  end

  it "shows an element removed from the first record's array (#11)" do
    out = run_cli(write("a.xml", identifiers: %w[111 222]),
                  write("b.xml", identifiers: %w[111]))

    expect(out).to include("- [2] (LocMods::Identifier)", '(String) "222"')
  end

  it "shows an element added to the second record's array (#11)" do
    out = run_cli(write("a.xml", identifiers: %w[111]),
                  write("b.xml", identifiers: %w[111 222]))

    expect(out).to include("+ [2] (LocMods::Identifier)", '(String) "222"')
  end

  it "shows the attribute and the index of a changed array element (#12)" do
    out = run_cli(write("a.xml", identifiers: %w[111]),
                  write("b.xml", identifiers: %w[999]))

    expect(out).to include("identifier (collection)", "[1] (LocMods::Identifier)",
                           "content (Lutaml::Model::Type::String)",
                           '- (String) "111"', '+ (String) "999"')
  end

  it "writes no ANSI escape when --color off" do
    out = run_cli(write("a.xml", identifiers: %w[111]),
                  write("b.xml", identifiers: %w[999]))

    expect(out).not_to include("\e[")
  end

  it "warns about a record with no URL instead of comparing it" do
    no_url = write("no-url.xml", url: nil)

    expect(run_cli(no_url, write("b.xml", identifiers: %w[111])))
      .to include("Record without URL found in file: #{no_url}")
  end

  it "names the file when a document cannot be parsed" do
    bad = File.join(dir, "malformed.xml")
    File.write(bad, "<modsCollection xmlns=\"http://www.loc.gov/mods/v3\"><mods>")

    expect { run_cli(bad) }
      .to raise_error(StandardError, /Error parsing file #{Regexp.escape(bad)}/)
  end
end
