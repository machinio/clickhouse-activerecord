module CoreExtensions
  module ActiveRecord
    module Migration
      module CommandRecorder
        def create_view(*args, &block)
          record(:create_view, args, &block)
        end

        def create_dictionary(*args, &block)
          record(:create_dictionary, args, &block)
        end

        private

        def invert_create_view(args)
          view_name, options = args
          [:drop_table, view_name, options]
        end

        def invert_create_dictionary(args)
          dictionary_name, _options = args
          [:drop_dictionary, dictionary_name, { if_exists: true }]
        end
      end
    end
  end
end
