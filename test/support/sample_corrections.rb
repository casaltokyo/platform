require_relative "old_site"

# Texts of an invented old site, what somebody found in them, and the approval.
module SampleCorrections
  include OldSite

  private

  # The first import publishes its texts.
  def bring(...)
    [Correction, ImportedRecord].each(&:delete_all)
    import(...)
  end

  def of(id) = here(id).record
  def live(id, language = "ca") = of(id).live_edition(language)

  def finding(old, new, language: "ca", text: "text_0_body", kind: "language", reason: "A spelling mistake", **more)
    {language:, text:, old:, new:, kind:, reason:, **more}.stringify_keys
  end

  def findings_for(owner, *corrections, **more)
    {record: "#{owner.class.name}/#{owner.id}", read: owner.newest_editions.to_h { [it.language, it.reading] }, corrections:, **more}.deep_stringify_keys
  end

  def load_file(*records)
    Dir.mktmpdir { |folder| Correction::FileLoader.new(Pathname(folder).join("findings.yml").tap { it.write records.to_yaml }).load }
  end

  # Loads them, and gives those of this record that wait.
  def found(owner, *corrections, **)
    problems = load_file(findings_for(owner, *corrections, **)).problems
    raise problems.to_sentence if problems.any?

    owner.corrections.reset.waiting.order(:id).to_a
  end

  def approve_all
    list = Correction::List.new
    Correction::Approval.new(corrections: list.groups.flat_map(&:corrections).map(&:mark), texts: list.new_texts.map(&:mark), by: members(:anna)).run
  end

  def write_here(owner, title, language: "ca", body: "<p>Hola</p>", by: members(:bernat))
    owner.reload.save_draft(language, seen: owner.newest_edition(language)&.mark, by:, title:, blocks: [{kind: "text", body:}])
  end

  def body(edition) = edition.blocks.reset.grep(Block::Text).map(&:html).join
end
