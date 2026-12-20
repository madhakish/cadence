require "base64"

# The Actions secret predates raw PAT support. Existing Match payloads
# contain a username and token and must never be encoded twice.
module CertsAuth
  class InvalidCredential < ArgumentError; end

  def self.api_header(value)
    raw_pat?(value) ? "Bearer #{value}" : "Basic #{value}"
  end

  def self.git_basic(value)
    return value unless raw_pat?(value)

    # GitHub HTTPS requires a nonempty username and authenticates the PAT.
    Base64.strict_encode64("x-access-token:#{value}")
  end

  def self.raw_pat?(value)
    return true if value.match?(/\A(?:github_pat_|ghp_)[A-Za-z0-9_]+\z/)
    return false if Base64.strict_decode64(value).match?(/\A[^:\s]+:[^:\s]+\z/)

    raise ArgumentError
  rescue ArgumentError
    raise InvalidCredential, "Set MATCH_GIT_BASIC_AUTHORIZATION to the raw certs PAT in GitHub Actions secrets"
  end
  private_class_method :raw_pat?
end
