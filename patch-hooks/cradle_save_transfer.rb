# encoding: UTF-8
# SPDX-License-Identifier: GPL-2.0-only
# Explicit local save transfer. Never changes the currently loaded game or source saves.
module CradleSaveTransfer
  KEY = :F7
  SLOT_COUNT = 64
  MAX_SAVE = 32 * 1024 * 1024
  MAX_NODES = 500_000
  SLOT = /\ASave(\d{3})\.rvdata2\z/i
  ID_RANGE = (10000..10999)
  MOD_STRING = /\A(?:\$?CMOD_|__cradle_mods[\/\\])/i
  @open = false
  class << self
    def patch_root
      File.realpath('..')
    end

    def same_path?(a, b)
      a.tr('\\', '/').downcase == b.tr('\\', '/').downcase
    end

    def contained?(path, parent)
      path.tr('\\', '/').downcase.start_with?(parent.tr('\\', '/').downcase.sub(/\/$/, '') + '/')
    end

    def original_root
      manifest = File.join(patch_root, 'install-manifest.json')
      raise 'Install manifest missing.' unless File.file?(manifest) && File.size(manifest) < 262144
      data = CradleMods::DataJSON.new(File.binread(manifest).force_encoding('UTF-8')).parse
      source = data['source']
      raise 'Original Steam game location is missing.' unless source.is_a?(String) && File.directory?(source)
      real = File.realpath(source)
      raise 'Original and patched locations overlap incorrectly.' if same_path?(real, patch_root) || contained?(real, patch_root)
      %w[en_us zh_cn].each do |lang|
        raise 'Original Steam game was not found.' unless File.file?(File.join(real, lang, 'Game.exe')) &&
          File.file?(File.join(real, lang, 'Data', 'Scripts.rvdata2'))
      end
      real
    end

    # The stock game replaces Dir.mkdir with a relative-path helper. Use the
    # original native alias for these already-validated absolute directories.
    def mkdir_native(path)
      if Dir.respond_to?(:lynn_mkdir)
        Dir.lynn_mkdir(path)
      else
        Dir.mkdir(path)
      end
    end

    def save_directory(root, create = false)
      folder = File.join(root, 'Save')
      mkdir_native(folder) if create && !File.exist?(folder)
      return folder unless File.exist?(folder)
      raise 'Save path is not a normal folder.' unless File.directory?(folder) && !File.symlink?(folder)
      real = File.realpath(folder)
      raise 'Save path redirects outside its game folder.' unless same_path?(real, folder)
      real
    end

    def folders(direction)
      stock = save_directory(original_root)
      patched = save_directory(patch_root)
      raise 'The two save folders must be separate.' if same_path?(stock, patched)
      direction == :export ? [patched, stock] : [stock, patched]
    end

    def slot_files(folder)
      return [] unless File.directory?(folder)
      Dir.entries(folder).select do |name|
        m = SLOT.match(name)
        m && (1..SLOT_COUNT).include?(m[1].to_i)
      end.sort_by { |name| name[4, 3].to_i }
    end

    def safe_slot(folder, name)
      m = SLOT.match(name)
      raise 'Invalid slot name.' unless m && (1..SLOT_COUNT).include?(m[1].to_i)
      path = File.join(folder, name)
      if File.exist?(path) || File.symlink?(path)
        raise "Unsafe save slot: #{name}" unless File.file?(path) && !File.symlink?(path) &&
          same_path?(File.realpath(path), path) && File.size(path) <= MAX_SAVE
      end
      path
    end

    def load_save_bytes(bytes)
      raise 'Save exceeds size limit.' if bytes.bytesize > MAX_SAVE
      # Cradle's preview-enabled format has exactly three Marshal records.
      # StringIO is not guaranteed in embedded Ruby, so use a bounded IO-like reader.
      io = SaveReader.new(bytes)
      header, preview, contents = Marshal.load(io), Marshal.load(io), Marshal.load(io)
      raise 'Unsupported save layout.' unless io.at_end? && header.is_a?(Hash) && contents.is_a?(Hash) &&
        [:system, :party, :actors, :map, :player].all? { |key| contents[key] } &&
        (preview.nil? || preview.is_a?(Array))
      [header, preview, contents]
    end

    def reserved?(id)
      id.is_a?(Integer) && ID_RANGE.include?(id)
    end

    def restored_active?; defined?(CradleRestoredContent) && CradleRestoredContent.enabled?; end
    def restored_ref?(value)
      return false unless restored_active?
      if value.is_a?(Game_BaseItem)
        id = value.instance_variable_get(:@item_id)
        return (value.is_armor? && id == 423) || (value.is_item? && id == 367)
      end
      (value.is_a?(RPG::Armor) && value.id == 423) || (value.is_a?(RPG::Item) && value.id == 367)
    end
    def custom_ref?(value)
      return true if restored_ref?(value)
      (value.is_a?(Game_BaseItem) && value.is_armor? && reserved?(value.instance_variable_get(:@item_id))) ||
        (value.is_a?(RPG::Armor) && reserved?(value.id))
    end

    def mod_string?(value)
      value.is_a?(String) && (value.match?(MOD_STRING) || value.include?('__cradle_mods/') || (restored_active? && value == CradleRestoredContent::GRAPHIC))
    end

    def actor_data(contents, id)
      list = contents[:actors].instance_variable_get(:@data)
      list.is_a?(Array) ? list[id] : nil
    end

    def stock_graphic(contents, id, kind)
      actor = actor_data(contents, id)
      stock = $data_actors && $data_actors[id]
      name_key = kind == :face ? :@face_name : :@character_name
      index_key = kind == :face ? :@face_index : :@character_index
      name = actor && actor.instance_variable_get(name_key)
      index = actor && actor.instance_variable_get(index_key)
      if !name.is_a?(String) || mod_string?(name) || name.empty?
        raise 'Missing native actor graphic.' unless stock
        name = kind == :face ? stock.face_name : stock.character_name
        index = kind == :face ? stock.face_index : stock.character_index
      end
      raise 'Could not restore a native graphic.' unless name.is_a?(String) && !mod_string?(name)
      [name, index.is_a?(Integer) ? index : 0]
    end

    # Visit the save's object graph, not current game globals; ignore primitive values.
    def walk(root)
      seen = {}
      pending = [root]
      until pending.empty?
        obj = pending.pop
        next if obj.nil? || obj.equal?(true) || obj.equal?(false) || obj.is_a?(Numeric) || obj.is_a?(Symbol) || obj.is_a?(Module)
        oid = obj.__id__
        next if seen[oid]
        seen[oid] = true
        raise 'Save object graph exceeds safety limit.' if seen.size > MAX_NODES
        yield obj
        case obj
        when Hash
          obj.each { |k, v| pending << k << v }
        when Array
          obj.each { |v| pending << v }
        when Struct
          obj.each { |v| pending << v }
        end
        obj.instance_variables.each { |key| pending << obj.instance_variable_get(key) }
      end
    end

    def clean(bytes)
      header, preview, contents = load_save_bytes(bytes)
      modified = false
      if restored_active? && CradleRestoredContent::AFFECTED.include?(contents[:map].instance_variable_get(:@map_id))
        raise 'Leave restored areas and resave before exporting to the original game.'
      end
      # Remove custom inventory and notification entries BEFORE clearing Game_BaseItem references.
      [contents[:party], contents[:storehouse]].compact.each do |container|
        armors = container.instance_variable_get(:@armors)
        if armors.is_a?(Hash)
          size = armors.size
          armors.delete_if { |id, _| reserved?(id) || (restored_active? && id == 423) }
          modified ||= size != armors.size
        end
        if restored_active?
          items = container.instance_variable_get(:@items)
          modified = true if items.is_a?(Hash) && items.delete(367)
        end
        entries = container.instance_variable_get(:@new_items)
        if entries.is_a?(Array)
          size = entries.size
          entries.delete_if { |entry| entry.is_a?(Array) && custom_ref?(entry[1]) }
          modified ||= size != entries.size
        end
      end
      walk(contents) do |obj|
        if obj.is_a?(Game_BaseItem) && custom_ref?(obj)
          obj.object = nil
          modified = true
        end
        obj.instance_variables.each do |key|
          if key.to_s.start_with?('@cradle_mod_', '@cradle_item_sort_')
            obj.remove_instance_variable(key)
            modified = true
          end
        end
        if mod_string?(obj.instance_variable_get(:@character_name))
          actor_id = obj.is_a?(Game_Actor) ? obj.id : 1
          name, index = stock_graphic(contents, actor_id, :character)
          obj.instance_variable_set(:@character_name, name)
          obj.instance_variable_set(:@character_index, index)
          modified = true
        end
        face = obj.instance_variable_get(:@face_name)
        if mod_string?(face)
          actor_id = obj.is_a?(Game_Actor) ? obj.id : (face.include?('companion') ? 7 : 1)
          name, index = stock_graphic(contents, actor_id, :face)
          obj.instance_variable_set(:@face_name, name)
          obj.instance_variable_set(:@face_index, index)
          modified = true
        end
      end
      # Current loader already produces stock save headers. Repair older mod aliases as well.
      entries = header[:characters]
      if entries.is_a?(Array)
        entries.each do |entry|
          next unless entry.is_a?(Array) && mod_string?(entry[0])
          name, index = stock_graphic(contents, 1, :character)
          entry[0], entry[1] = name, index
          actor = actor_data(contents, 1)
          entry[3] = actor.instance_variable_get(:@name) if entry.size >= 4 && actor
          modified = true
        end
      end
      # Fail closed for unknown mod references rather than exporting a risky save.
      [header, contents].each do |root|
        walk(root) do |obj|
          raise 'Unrecognized mod reference remains in save.' if mod_string?(obj) || custom_ref?(obj) ||
            obj.class.name.to_s.start_with?('CradleMods::') ||
            obj.instance_variables.any? { |key| key.to_s.start_with?('@cradle_mod_') }
        end
      end
      return [bytes, false] unless modified
      # Save previews can contain the outfit itself. A neutral preview keeps the native
      # 224x160 preview format without carrying mod artwork into the original game.
      preview = Array.new(224) { Array.new(160, 0x191919) } if preview
      cleaned = Marshal.dump(header) + Marshal.dump(preview) + Marshal.dump(contents)
      load_save_bytes(cleaned) # verify all three records before staging
      [cleaned, true]
    end

    def signature(path)
      File.file?(path) ? [File.size(path), File.mtime(path)] : nil
    end

    def plan(direction)
      src, dst = folders(direction)
      names = slot_files(src)
      raise 'No save slots found.' if names.empty?
      {direction: direction, src: src, dst: dst, names: names,
       signatures: names.map { |name| [signature(safe_slot(src, name)), signature(safe_slot(dst, name))] },
       conflicts: names.count { |name| File.exist?(safe_slot(dst, name)) }}
    end

    def unique_folder(parent, label)
      stamp = Time.now.strftime('%Y%m%d-%H%M%S')
      100.times do |i|
        name = "#{label}-#{stamp}-#{Process.pid}-#{i}"
        path = File.join(parent, name)
        begin
          mkdir_native(path)
          return path
        rescue Errno::EEXIST
        end
      end
      raise 'Could not reserve a unique transfer folder.'
    end

    def backup_root
      root = File.join(patch_root, 'SaveTransferBackups')
      mkdir_native(root) unless File.exist?(root)
      raise 'Unsafe backup folder.' unless File.directory?(root) && !File.symlink?(root) && same_path?(File.realpath(root), root)
      root
    end

    def write_new(path, bytes)
      File.open(path, File::WRONLY | File::CREAT | File::EXCL | File::BINARY) { |file| file.write(bytes) }
      raise 'Transfer write verification failed.' unless File.binread(path) == bytes
    end

    def execute(plan_data)
      direction = plan_data[:direction]
      src, dst = folders(direction)
      raise 'Save folders changed; reopen transfer menu.' unless same_path?(src, plan_data[:src]) && same_path?(dst, plan_data[:dst])
      raise 'Save slots changed; reopen transfer menu.' unless slot_files(src) == plan_data[:names]
      raise 'Save files changed; reopen transfer menu.' unless plan_data[:names].map { |name| [signature(safe_slot(src, name)), signature(safe_slot(dst, name))] } == plan_data[:signatures]
      # Parse and sanitize every source before writing any destination slot.
      staged = []
      staged_bytes = 0
      sanitized = 0
      plan_data[:names].each do |name|
        path = safe_slot(src, name)
        bytes = File.binread(path)
        if direction == :export
          output, changed = clean(bytes)
          sanitized += 1 if changed
        else
          load_save_bytes(bytes)
          output = bytes
        end
        destination = safe_slot(dst, name)
        old = File.file?(destination) ? File.binread(destination) : nil
        next if old == output
        staged_bytes += output.bytesize + (old ? old.bytesize : 0)
        raise 'Transfer exceeds the 128 MiB safe batch limit.' if staged_bytes > 128 * 1024 * 1024
        staged << [name, output, old]
      end
      return {copied: 0, sanitized: sanitized, backup: nil} if staged.empty?
      # Backups live in the patched installation; never in Steam's watched Save directory.
      backup = unique_folder(backup_root, direction.to_s)
      staged.each { |name, _, old| write_new(File.join(backup, name), old) if old }
      # Create and verify a destination-local staging area before replacing a single slot.
      dst = save_directory(File.dirname(dst), true)
      stage = unique_folder(dst, '.cradle-transfer')
      completed = []
      begin
        staged.each { |name, output, _| write_new(File.join(stage, name), output) }
        staged.each do |name, _, old|
          target = safe_slot(dst, name)
          now = File.file?(target) ? File.binread(target) : nil
          raise "Save #{name} changed during transfer." unless now == old
        end
        staged.each do |name, _, old|
          target = safe_slot(dst, name)
          # Move the old slot into the staging directory before installing its replacement.
          # Record the operation first so a failed second rename is rollback-safe.
          previous = File.join(stage, 'previous-' + name)
          File.rename(target, previous) if old
          completed << [target, previous, !old.nil?]
          File.rename(File.join(stage, name), target)
        end
      rescue StandardError => error
        rollback_failed = false
        completed.reverse_each do |target, previous, had_old|
          begin
            File.delete(target) if File.file?(target)
            File.rename(previous, target) if had_old
          rescue StandardError
            rollback_failed = true
          end
        end
        raise "#{error.message} Backup: #{File.basename(backup)}#{rollback_failed ? ' (manual recovery required)' : ''}"
      ensure
        # Only remove exact files created by this invocation; no recursive deletion.
        if stage && File.directory?(stage)
          if !defined?(rollback_failed) || !rollback_failed
            staged.each do |name, _, _|
              [name, 'previous-' + name].each do |leaf|
                f = File.join(stage, leaf)
                File.delete(f) if File.file?(f)
              rescue StandardError
              end
            end
            Dir.rmdir(stage) rescue nil
          end
        end
      end
      {copied: staged.size, sanitized: sanitized, backup: File.basename(backup)}
    end

    def cn?
      CradleMods.locale == 'zh_cn'
    end

    def tr(en, cn)
      cn? ? cn : en
    end

    def log(message)
      File.open('save-transfer.log', 'a') { |f| f.puts("#{Time.now.strftime('%Y-%m-%d %H:%M:%S')} #{message}") }
    rescue StandardError
    end

    def open_menu
      return if @open
      @open = true
      begin
        menu = Menu.new
        menu.run
        if menu.imported? && SceneManager.scene_is?(Scene_Title)
          command = SceneManager.scene.instance_variable_get(:@command_window)
          command.refresh if command && command.respond_to?(:refresh)
        end
      rescue StandardError => e
        log("menu error #{e.class}: #{e.message}")
      ensure
        menu.dispose if menu
        @open = false
      end
    end

    def install
      Input.singleton_class.prepend(InputHook)
    end
  end

  # Marshal.load needs read/getbyte; this prevents reliance on external extensions.
  class SaveReader
    def initialize(bytes); @bytes = bytes; @pos = 0; end
    def getbyte
      value = @bytes.getbyte(@pos)
      @pos += 1 if value
      value
    end
    def read(count = nil)
      return nil if @pos >= @bytes.bytesize && count != 0
      count ||= @bytes.bytesize - @pos
      data = @bytes.byteslice(@pos, count)
      @pos += data.bytesize
      data
    end
    def binmode; self; end
    def at_end?; @pos == @bytes.bytesize; end
  end

  module InputHook
    def update(*args)
      result = super
      if Input.trigger?(CradleSaveTransfer::KEY) && SceneManager.scene_is?(Scene_Title) && !(defined?(CradleSettingsHub) && CradleSettingsHub.open?)
        CradleSaveTransfer.open_menu
      end
      result
    end
  end

  class Menu
    def initialize
      @w = [Graphics.width - 28, 550].min
      @h = [Graphics.height - 28, 330].min
      @bitmap = Bitmap.new(@w, @h)
      @sprite = Sprite.new
      @sprite.bitmap = @bitmap
      @sprite.x = (Graphics.width - @w) / 2
      @sprite.y = (Graphics.height - @h) / 2
      @sprite.z = 99990
      @selected = 0
      @state = :main
      @closed = false
      @plan = nil
      @message = []
      @imported = false
    end

    def imported?; @imported; end
    def t(en, cn); CradleSaveTransfer.tr(en, cn); end

    def line(y, text, color = Color.new(222, 222, 222), size = 18)
      @bitmap.font.size = size
      @bitmap.font.color = color
      @bitmap.draw_text(16, y, @w - 32, 25, text.to_s)
    end

    def options
      case @state
      when :main then [t('Export all saves to Steam game', '导出全部存档到原版游戏'), t('Import all original saves', '导入原版游戏的全部存档'), t('Close', '关闭')]
      when :confirm then [t('Cancel', '取消'), t('Confirm transfer', '确认传输')]
      when :working then []
      else [t('Back', '返回')]
      end
    end

    def draw
      @bitmap.clear
      @bitmap.fill_rect(0, 0, @w, @h, Color.new(14, 16, 21, 248))
      @bitmap.fill_rect(0, 0, @w, 2, Color.new(180, 155, 105))
      line(12, t('SAVE TRANSFER  /  F7', '存档传输  /  F7'), Color.new(238, 217, 174), 23)
      @bitmap.fill_rect(16, 46, @w - 32, 1, Color.new(86, 83, 76))
      details = case @state
      when :main
        [t('Transfers only saves already written to disk.', '仅传输已保存到磁盘的存档。'),
         t('Export removes outfit-mod content from copies.', '导出时从副本中移除服装模组内容。'),
         t('Close the original game first. Replaced slots are backed up.', '请先关闭原版游戏。覆盖的存档将自动备份。')]
      when :confirm
        direction = @plan[:direction] == :export ? t('Export to the original game', '导出到原版游戏') : t('Import to Smooth Patch', '导入流畅补丁')
        [direction, t("#{@plan[:names].size} slots; #{@plan[:conflicts]} matching destination slots.", "#{@plan[:names].size} 个存档；#{@plan[:conflicts]} 个目标同名存档。"), t('Matching slots will be replaced after backup.', '备份后将覆盖同名存档。')]
      else @message
      end
      details.first(4).each_with_index { |text, i| line(57 + i * 24, text, Color.new(193, 194, 199), 16) }
      y = 159
      options.each_with_index do |label, i|
        @bitmap.fill_rect(16, y + i * 39, @w - 32, 34, Color.new(72, 56, 39)) if i == @selected
        line(y + i * 39 + 4, label, i == @selected ? Color.new(255, 228, 167) : Color.new(206, 207, 210), 18)
      end
      line(@h - 29, t('Up/Down: select    Enter: confirm    Esc/F7: close', '上下键：选择    确认键：确认    Esc/F7：关闭'), Color.new(162, 162, 167), 15)
    end

    def run
      draw
      # Modal overlay: advance only rendering/input, not map events, battle or gameplay.
      # Drain the opening key to avoid immediately closing on the same trigger.
      Graphics.update
      Input.update
      until @closed
        if Input.trigger?(:F7) || Input.trigger?(:B)
          if @state == :main
            @closed = true
          else
            @state = :main; @selected = 0; draw
          end
        elsif Input.trigger?(:UP)
          @selected = (@selected - 1) % options.size; draw
        elsif Input.trigger?(:DOWN)
          @selected = (@selected + 1) % options.size; draw
        elsif Input.trigger?(:C)
          choose
          draw unless @closed
        end
        Graphics.update
        Input.update
      end
    end

    def choose
      if @state == :main
        if @selected == 2
          @closed = true
          return
        end
        @plan = CradleSaveTransfer.plan(@selected == 0 ? :export : :import)
        @state = :confirm; @selected = 0
      elsif @state == :confirm
        if @selected == 0
          @state = :main; @selected = 0
          return
        end
        @message = [t('Preparing and validating saves. Please wait.', '正在准备并验证存档，请稍候。')]
        @state = :working; @selected = -1; draw; Graphics.update
        result = CradleSaveTransfer.execute(@plan)
        @imported = true if @plan[:direction] == :import && result[:copied] > 0
        @message = [t("Done. #{result[:copied]} save slots copied.", "完成。已复制 #{result[:copied]} 个存档。"),
          t("#{result[:sanitized]} modded exports cleaned.", "已清理 #{result[:sanitized]} 个模组存档。"),
          t('Backups: SaveTransferBackups (if files changed).', '备份：SaveTransferBackups（如有文件变更）。'),
          (@plan[:direction] == :export ? t('Steam Cloud: launch through Steam and exit normally.', 'Steam 云：请通过 Steam 启动并正常退出。') : t('Load an imported slot from the title screen.', '请在标题画面读取导入的存档。'))]
        @state = :result; @selected = 0
        CradleSaveTransfer.log("#{@plan[:direction]} #{result.inspect}")
      else
        @state = :main; @selected = 0
      end
    rescue StandardError => e
      CradleSaveTransfer.log("Transfer refused: #{e.class}: #{e.message}")
      text = e.message.to_s
      @message = [t('Transfer stopped. See save-transfer.log.', '传输已停止。请查看 save-transfer.log。'), text[0, 55], text[55, 55].to_s]
      @state = :result; @selected = 0
    end

    def dispose
      @sprite.dispose if @sprite && !@sprite.disposed?
      @bitmap.dispose if @bitmap && !@bitmap.disposed?
    end
  end
end

CradleSaveTransfer.install
