# encoding: UTF-8

module Google
  module PageSpeed
    # Shared by the latest result and the history, so a figure added to one
    # can't be missing from the other.
    module Run
      extend ActiveSupport::Concern
      include Mongoid::Document

      SCORES = %i[performance accessibility best_practices seo].freeze
      MEASURES = %i[
        lab_lcp_ms lab_cls lab_tbt_ms lab_fcp_ms lab_speed_index_ms
        field_lcp_ms field_inp_ms field_cls
      ].freeze

      included do
        # Apart from the blog's live database, so Google's copies can't crowd
        # it out of its storage (see config/mongoid.yml).
        store_in client: :google

        field :url, type: String
        field :page_path, type: String
        field :strategy, type: String
        field :fetched_at, type: Time
        [*SCORES, *MEASURES].each { |figure| field figure, type: Float }
        field :field_category, type: String
        field :field_source, type: String
        field :error, type: String
      end
    end
  end
end
