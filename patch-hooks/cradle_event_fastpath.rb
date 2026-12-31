# encoding: UTF-8
# SPDX-License-Identifier: GPL-2.0-only
# Compile only the exact, locally audited, self-contained stock event programs.
# The whitelist contains fingerprints, not game scripts. Every invocation still
# executes the stock program, on its current interpreter, with current game
# state and Steam responses. All other evals retain their original binding.
module CradleEventFastpath
  ENABLE_PATH = File.expand_path('cradle-event-fastpath.txt', Dir.pwd)
  APPROVED = {
    condition: {
      49 => %w[49ba2ff24af4534d5bdfa78fd1dabe824d040cd97743930c724cb5f5dc93dd4d],
      51 => %w[950cc50cc92e8badacb64fc5ac909c8708d24753c31467d7dcdf7716214004c5
               208e2860cd2d540f77c15cb65498c0234a02d5c3fbf00a95e3d6a8ceae689332
               c9aa48efc2ab5a3e3144d28d396afba83e5a8c3d1a14e5f46eb1933bc045e847]
    },
    command: {
      18 => %w[5df39a556e4c8d0b41fc7f967bdd7a4d99aecd01c1b6d3262a9efb8d8a45e569
               1d46cdf761a766a7575c89411fa1ffd8c7fc9a93720998c63ce004448c64f574
               058b7d07a31754059fc1750031bcbe1679fa7714c7e55e3a0f7949b95335b64d
               23c437ec19d466313911057f5c2540bcc9819913e9738bfef9fc1b4c74c23310],
      290 => %w[c367b80b1d87e8e22b8dfb8e3402c386cfb8981c588921e115cda22995d0f50c],
      291 => %w[c72b3ef4d53cb53f940367cf452e5c90c8dd88ef3bead7c012e2a5721ba4f557
                5361f1b14d71f150a86a690d108189513af419eb0a15c18e90d803b023ad6aa0],
      336 => %w[8565f95d089d7d11eee109333e7e03d8df7e120c33de2d51d9578d57ec0a8a22],
      342 => %w[19edef03a26edf80c15d3cdc89a4664d2ae2575dcba6811888ce5d1304213a47],
      1830 => %w[9130f981128731d4a421e33a9b039683d9be46509b670674648f2ac980f06153],
      1908 => %w[9a4eacab9f77ecb3084b3018d7f90d9b54a18cd5836a76ad63055f2405e5b1f3]
    }
  }.freeze
  # mkxp-z's embedded Ruby does not reliably expose digest/sha2. This small
  # SHA-256 implementation is used only on the first occurrence of a candidate
  # string with a whitelisted byte length, never per frame for cached programs.
  MASK = 0xffffffff
  K = [
    0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
    0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
    0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
    0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
    0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
    0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
    0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
    0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2
  ].freeze
  @compiled = { condition: {}, command: {} }
  @declined = { condition: {}, command: {} }
  @enabled = false
  @calls = 0
  @fallback_calls = 0

  def self.ror(value, bits)
    ((value >> bits) | (value << (32 - bits))) & MASK
  end

  def self.sha256(source)
    length = source.bytesize
    data = source.b + "\x80".b + ("\0".b * ((55 - length) % 64)) + [length * 8].pack('Q>')
    h = [0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19]
    (data.bytesize / 64).times do |block|
      w = data.byteslice(block * 64, 64).unpack('N*')
      16.upto(63) do |i|
        s0 = ror(w[i-15],7) ^ ror(w[i-15],18) ^ (w[i-15] >> 3)
        s1 = ror(w[i-2],17) ^ ror(w[i-2],19) ^ (w[i-2] >> 10)
        w << ((w[i-16] + s0 + w[i-7] + s1) & MASK)
      end
      a,b,c,d,e,f,g,x = h
      64.times do |i|
        t1 = (x + (ror(e,6)^ror(e,11)^ror(e,25)) + ((e&f)^((~e)&g)) + K[i] + w[i]) & MASK
        t2 = ((ror(a,2)^ror(a,13)^ror(a,22)) + ((a&b)^(a&c)^(b&c))) & MASK
        x,g,f,e,d,c,b,a = g,f,e,(d+t1)&MASK,c,b,a,(t1+t2)&MASK
      end
      h = h.zip([a,b,c,d,e,f,g,x]).map { |left,right| (left + right) & MASK }
    end
    h.pack('N*').unpack1('H*')
  end

  def self.install
    return unless File.file?(ENABLE_PATH) && defined?(Game_Interpreter)
    raise 'SHA256 self-test failed' unless
      sha256('abc') == 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad' &&
      sha256('') == 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855'
    @enabled = true
    CradleDiagnostic.log('event fastpath: enabled (exact stock script fingerprints only)')
  rescue StandardError, NotImplementedError => error
    @enabled = false
    CradleDiagnostic.log("event fastpath: skipped: #{error.class}: #{error.message}")
  end

  def self.cached?(kind, source)
    return false unless @enabled
    return fallback unless source.instance_of?(String)
    table = @compiled[kind]
    return true if table.key?(source)
    candidates = APPROVED[kind][source.bytesize]
    return fallback unless candidates && source.ascii_only? && !@declined[kind].key?(source)
    digest = sha256(source)
    unless candidates.any? { |candidate| candidate.casecmp?(digest) }
      decline(kind, source)
      return fallback
    end
    # The audited programs are self-contained, with only their own locals.
    # They use the same Game_Interpreter receiver and constant scope as before.
    method = :"__cradle_stock_event_#{digest}"
    Game_Interpreter.class_eval("def #{method}\n#{source}\nend", 'cradle-approved-event', 1)
    Game_Interpreter.send(:private, method)
    table[source] = method
    CradleDiagnostic.log("event fastpath: verified #{kind} #{digest[0, 12]}")
    true
  rescue SyntaxError, StandardError, NotImplementedError => error
    decline(kind, source)
    CradleDiagnostic.log("event fastpath: original eval retained: #{error.class}")
    fallback
  end

  def self.fallback
    @fallback_calls += 1
    false
  end

  def self.decline(kind, source)
    table = @declined[kind]
    table.clear if table.size >= 64
    table[source] = true
  end

  def self.run(receiver, kind, source)
    @calls += 1
    # Do not rescue a stock program error here: the original interpreter
    # handles it, exactly as it handles errors from the native eval.
    receiver.__send__(@compiled[kind].fetch(source))
  end

  def self.metrics
    # The original game overrides Array#sum; avoid its block semantics.
    { event_fastpath_compiled: @compiled[:condition].size + @compiled[:command].size,
      event_fastpath_calls: @calls, event_fastpath_fallback_calls: @fallback_calls }
  end
end

CradleEventFastpath.install
