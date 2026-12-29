# encoding: UTF-8
# SPDX-License-Identifier: GPL-2.0-only
# F8: mute this Windows process's audio sessions only. No audio restarts,
# changes to saved volume settings, or system-wide mute.
module CradleMute
  KEY = :F8
  RESCAN_INTERVAL = 120
  @muted = false
  @changed = {}
  @ticks = 0
  @available = false

  class << self
    attr_reader :muted, :changed

    def log(message)
      CradleDiagnostic.log("mute: #{message}") if defined?(CradleDiagnostic)
    rescue StandardError
      nil
    end

    def guid(text)
      a, b, c, d, e = text.split('-')
      [a.to_i(16), b.to_i(16), c.to_i(16)].pack('L<S<S<') + [d + e].pack('H*')
    end

    def init_api
      return false unless defined?(System) && System.is_windows?
      require 'fiddle'
      # Some static mkxp-z builds load the native extension but skip its Ruby
      # wrapper. Fiddle's C call trampoline expects these thread-local setters.
      { win32_last_error: :__FIDDLE_WIN32_LAST_ERROR__,
        win32_last_socket_error: :__FIDDLE_WIN32_LAST_SOCKET_ERROR__,
        last_error: :__FIDDLE_LAST_ERROR__ }.each do |name, storage|
        writer = "#{name}=".to_sym
        Fiddle.define_singleton_method(name) { Thread.current[storage] } unless Fiddle.respond_to?(name)
        Fiddle.define_singleton_method(writer) { |value| Thread.current[storage] = value } unless Fiddle.respond_to?(writer)
      end
      @ptr_type = Fiddle::TYPE_VOIDP
      @int_type = Fiddle::TYPE_INT
      @ptr_size = Fiddle::SIZEOF_VOIDP
      @abi = defined?(Fiddle::Function::STDCALL) ? Fiddle::Function::STDCALL : Fiddle::Function::DEFAULT
      @ole = Fiddle::Handle.new('ole32.dll')
      @kernel = Fiddle::Handle.new('kernel32.dll')
      @initialize = function(@ole['CoInitializeEx'], [@ptr_type, @int_type])
      @uninitialize = function(@ole['CoUninitialize'], [], Fiddle::TYPE_VOID)
      @create = function(@ole['CoCreateInstance'], [@ptr_type, @ptr_type, @int_type, @ptr_type, @ptr_type])
      @free = function(@ole['CoTaskMemFree'], [@ptr_type], Fiddle::TYPE_VOID)
      @length = function(@kernel['lstrlenW'], [@ptr_type])
      @enumerator_class = guid('BCDE0395-E52F-467C-8E3D-C4579291692E')
      @enumerator_iid = guid('A95664D2-9614-4F35-A746-DE8DB63617E6')
      @manager_iid = guid('77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F')
      @control_iid = guid('BFB7FF88-7239-4FC9-8FA2-07C950BE9C6D')
      @volume_iid = guid('87CE5498-68D6-44E5-9215-6DA47EF883D8')
      true
    end

    def function(address, types, result = @int_type)
      Fiddle::Function.new(address, types, result, @abi)
    end

    def buffer(bytes)
      p = Fiddle::Pointer.malloc(bytes, Fiddle::RUBY_FREE)
      p[0, bytes] = "\0" * bytes
      p
    end

    def pointer_at(p, offset = 0)
      address = p[offset, @ptr_size].unpack1('J')
      address == 0 ? nil : Fiddle::Pointer.new(address)
    end

    def call(obj, slot, types, *args)
      table = pointer_at(obj)
      address = pointer_at(table, slot * @ptr_size)
      function(address, [@ptr_type] + types).call(obj, *args)
    end

    def check(hr)
      raise "Core Audio HRESULT 0x#{(hr & 0xffffffff).to_s(16)}" if hr < 0
      hr
    end

    def interface(obj, slot, types, *args)
      out = buffer(@ptr_size)
      check(call(obj, slot, types + [@ptr_type], *args, out))
      result = pointer_at(out)
      raise 'Core Audio returned no interface' unless result
      result
    end

    def release(obj)
      call(obj, 2, []) if obj
    end

    def int_value(obj, slot)
      out = buffer(4)
      hr = call(obj, slot, [@ptr_type], out)
      [hr, out[0, 4].unpack1('L<')]
    end

    def session_id(control)
      out = buffer(@ptr_size)
      check(call(control, 13, [@ptr_type], out)) # GetSessionInstanceIdentifier
      str = pointer_at(out)
      return nil unless str
      begin
        size = @length.call(str)
        raise 'Invalid audio session identifier' unless size.between?(1, 32768)
        str[0, size * 2] # stable UTF-16 identifier; never used as a file path
      ensure
        @free.call(str)
      end
    end

    def each_session
      init_hr = @initialize.call(0, 0) # COINIT_MULTITHREADED
      # RPC_E_CHANGED_MODE means COM is already initialized in another apartment.
      check(init_hr) unless (init_hr & 0xffffffff) == 0x80010106
      begin
        out = buffer(@ptr_size)
        check(@create.call(@enumerator_class, 0, 23, @enumerator_iid, out))
        enumerator = pointer_at(out)
        devices = interface(enumerator, 3, [@int_type, @int_type], 0, 1) # active render endpoints
        hr, count = int_value(devices, 3)
        check(hr)
        count.times do |i|
          device = manager = sessions = nil
          begin
            device = interface(devices, 4, [@int_type], i)
            manager = interface(device, 3, [@ptr_type, @int_type, @ptr_type], @manager_iid, 23, 0)
            sessions = interface(manager, 5, []) # IAudioSessionManager2::GetSessionEnumerator
            hr, session_count = int_value(sessions, 3)
            check(hr)
            session_count.times do |j|
              session = control = volume = nil
              begin
                session = interface(sessions, 4, [@int_type], j)
                control = interface(session, 0, [@ptr_type], @control_iid)
                result, pid = int_value(control, 14) # IAudioSessionControl2::GetProcessId
                # S_OK only: do not modify a shared/multi-process audio session.
                next unless result == 0 && pid == Process.pid
                key = session_id(control)
                next unless key
                volume = interface(control, 0, [@ptr_type], @volume_iid)
                result, mute = int_value(volume, 6) # ISimpleAudioVolume::GetMute
                check(result)
                yield key, volume, mute != 0
              rescue StandardError => error
                report_once(error)
              ensure
                release(volume)
                release(control)
                release(session)
              end
            end
          rescue StandardError => error
            report_once(error)
          ensure
            release(sessions)
            release(manager)
            release(device)
          end
        end
      ensure
        release(devices)
        release(enumerator)
        @uninitialize.call if init_hr == 0 || init_hr == 1
      end
    end

    def report_once(error)
      text = "#{error.class}: #{error.message}"
      return if @last_error == text
      @last_error = text
      log(text)
    end

    def apply_mute
      count = 0
      each_session do |key, volume, already_muted|
        unless already_muted
          check(call(volume, 5, [@int_type, @ptr_type], 1, 0))
          @changed[key] = true # restore only sessions the shortcut actually muted
        end
        count += 1
      end
      count
    end

    def restore
      return if @changed.empty?
      each_session do |key, volume, _already_muted|
        next unless @changed[key]
        check(call(volume, 5, [@int_type, @ptr_type], 0, 0))
        @changed.delete(key)
      end
    rescue StandardError => error
      report_once(error)
    end

    def show_indicator(count)
      label = count > 0 ? 'F8  MUTED' : 'F8  MUTE PENDING'
      return if @indicator && !@indicator.disposed? && @indicator_label == label
      hide_indicator
      @indicator = Sprite.new
      @indicator_label = label
      @indicator.bitmap = Bitmap.new(145, 24)
      @indicator.bitmap.fill_rect(0, 0, 145, 24, Color.new(0, 0, 0, 190))
      @indicator.bitmap.font.size = 15
      @indicator.bitmap.draw_text(0, 0, 145, 24, label, 1)
      @indicator.x = Graphics.width - 153
      @indicator.y = 8
      @indicator.z = 99999
    rescue StandardError => error
      report_once(error)
    end

    def hide_indicator
      return unless @indicator
      @indicator.bitmap.dispose if @indicator.bitmap && !@indicator.bitmap.disposed?
      @indicator.dispose unless @indicator.disposed?
      @indicator = nil
      @indicator_label = nil
    rescue StandardError => error
      report_once(error)
    end

    def toggle
      return unless @available
      if @muted
        @muted = false
        @restore_retries = 5
        restore
        hide_indicator
      else
        @muted = true
        @ticks = 0
        show_indicator(apply_mute)
      end
      log("F8 #{@muted ? 'muted' : 'unmuted'}; changed sessions=#{@changed.size}")
    rescue StandardError => error
      report_once(error)
    end

    def update
      return unless @available
      toggle if Input.trigger?(KEY)
      if @muted || (!@changed.empty? && @restore_retries.to_i > 0)
        @ticks += 1
        if @ticks >= RESCAN_INTERVAL
          @ticks = 0
          if @muted
            show_indicator(apply_mute)
          else
            @restore_retries -= 1
            restore
          end
        end
      end
    rescue StandardError => error
      report_once(error)
    end

    def install
      @available = init_api
      return log('F8 unavailable on this runtime') unless @available
      Input.singleton_class.prepend(InputHook)
      at_exit { restore }
      log('F8 game-only mute installed')
    rescue StandardError, LoadError => error
      report_once(error)
    end
  end

  module InputHook
    def update(*args)
      result = super
      CradleMute.update
      result
    end
  end
end

CradleMute.install
