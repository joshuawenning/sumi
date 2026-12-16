module Sumi
  class Error < StandardError; end
  class ContentError < Error; end
  class TemplateError < Error; end
end
