# encoding: UTF-8
# SPDX-License-Identifier: GPL-2.0-only
# Scoped authorized historical restoration bundle.
# Credit: Yeongwonhan-Jeolmang, cradle-of-nightmare-restored-content (MIT),
# for documenting the removed quests and the runtime-injection approach.
module CradleRestoredContent
  MAPS = [450, 453].freeze
  AFFECTED = [39, 254, 450, 453].freeze
  ITEM = 367
  ARMOR = 423
  GRAPHIC = '乐晴-蕾克'
  TILES = {
    39 => [[15,11,0,3634,3632],[16,11,0,3652,3632],[17,11,0,3652,0],[18,11,0,3633,3632],
           [15,11,1,3394,3392],[16,11,1,3412,3392],[17,11,1,3428,0],[18,11,1,3024,3008],
           [17,12,1,3394,3392],[16,10,2,625,690],[17,10,2,625,672],[17,11,2,699,680]],
    254 => [[33,45,0,1585,1537],[33,46,0,1651,1537],[33,45,2,0,450]]
  }.freeze
  SOURCE_FILES = %w[Items Armors MapInfos Map039 Map254 Map450 Map453].freeze
  TRANSLATIONS = {
    '一只执拗的老羊，不肯让开的样子。' => 'A stubborn old sheep refuses to move.', 
    '使用\C[10]鳞粉\C[0]' => 'Use \C[10]Scale Powder\C[0]',
    '交易' => 'Trade', '离开' => 'Leave',
    '总感觉被耍了......' => 'I feel like I was tricked...',
    '貌似是没锁好的门。' => "The door doesn't seem to be locked properly."
  }.freeze
  class << self
    def root; File.expand_path('..', Dir.pwd); end
    def source; File.join(root, 'RestoredContent', 'Source'); end
    def marker; File.join(root, 'RestoredContent', 'enabled'); end
    def enabled?; File.file?(marker); end
    def english?; File.basename(Dir.pwd).downcase == 'en_us'; end
    def log(s)
      CradleDiagnostic.log("restored content: #{s}") if defined?(CradleDiagnostic)
    rescue StandardError
      nil
    end
    def ready?
      SOURCE_FILES.all? { |name| File.file?(File.join(source, name + '.rvdata2')) } &&
        %w[en_us zh_cn].all? { |lang| File.file?(File.join(root, lang, 'Graphics', 'Characters', GRAPHIC + '.png')) }
    end
    def read_old(name)
      raise 'Unknown historical resource' unless SOURCE_FILES.include?(name)
      # Read only the explicitly provisioned scoped restoration bundle.
      path = File.join(source, name + '.rvdata2')
      raise "Missing historical resource #{name}" unless File.file?(path) && File.size(path) <= 32 * 1024 * 1024
      Marshal.load(File.binread(path))
    end
    def native(name)
      Marshal.load(File.binread("Data/#{name}.rvdata2"))
    end
    def duplicate(x); Marshal.load(Marshal.dump(x)); end
    def blank?(x); x.nil? || x.name.to_s.empty?; end
    def localize(x)
      case x
      when String
        TRANSLATIONS[x] || x
      when Array
        x.map! { |v| localize(v) }
      else x
      end
    end
    def translate_event(ev)
      return ev unless english?
      ev.pages.each { |p| p.list.each { |c| c.parameters = localize(c.parameters) if [101,102,401,402,405].include?(c.code) } }
      ev
    end
    def validate
      raise 'Restoration files are missing' unless ready?
      items, armors, infos = native('Items'), native('Armors'), native('MapInfos')
      raise 'A newer game uses the restored item or outfit IDs' unless blank?(items[ITEM]) && blank?(armors[ARMOR])
      raise 'A newer game uses the restored map IDs' unless MAPS.all? { |id| !infos[id] && !File.exist?(sprintf('Data/Map%03d.rvdata2', id)) }
      sys = native('System')
      raise 'Quest switches have changed' unless sys.switches[297] == '鳞粉使用了2' && sys.switches[298] == '鳞粉使用了'
      old_items, old_armors, old_infos = read_old('Items'), read_old('Armors'), read_old('MapInfos')
      raise 'Incorrect restoration bundle' unless old_items[ITEM].name == '妖精的鳞粉' &&
        old_armors[ARMOR].name == '裁判之红~T.R' && MAPS.all? { |id| old_infos[id] }
      [39,254].each do |id|
        map = native(sprintf('Map%03d', id))
        validate_map(id, map)
        old = read_old(sprintf('Map%03d', id))
        ids = id == 39 ? [62,93] : [109,272]
        raise 'Historical events missing' unless ids.all? { |e| old.events[e] }
      end
      MAPS.each { |id| raise 'Invalid historical map' unless read_old(sprintf('Map%03d', id)).is_a?(RPG::Map) }
      true
    end
    def validate_map(id, map)
      ids = id == 39 ? [62,93] : [272]
      raise 'Restored event IDs in use' if ids.any? { |e| map.events[e] }
      if id == 254
        door = map.events[109]
        raise 'Battlegrounds door changed' unless door && door.x == 33 && door.y == 46 &&
          door.pages.size == 1 && door.pages[0].list.map(&:code) == [0]
      end
      raise 'Map tiles changed since the supported build' unless TILES[id].all? { |x,y,z,now,_was| map.data[x,y,z] == now }
    end
    def prepare
      validate
      @items = read_old('Items')[ITEM]
      @armor = read_old('Armors')[ARMOR]
      @infos = read_old('MapInfos').select { |id,_| MAPS.include?(id) }
      if english?
        @items.name = 'Fairy Scale Powder'
        @items.description = "A precious golden powder that induces sleep.\nWhere could it be useful? | \\C[17]Key Item\\C[0]"
        @armor.name = 'Red Trial'
        @armor.description = "A peculiar red-hooded outfit. | \\C[17]Outerwear\\C[0]"
        @infos[453].name = 'Dream of ■■■'
      end
      @prepared = true
    end
    def apply_list(data, obj)
      data[obj.id] = duplicate(obj) if data && blank?(data[obj.id])
      data
    end
    def apply_globals
      apply_list($data_items, @items)
      apply_list($data_armors, @armor)
      @infos.each { |id, info| $data_mapinfos[id] = duplicate(info) } if $data_mapinfos
    end
    def activate!
      return true if enabled? && @prepared
      prepare
      # Commit the one-time opt-in only after every input has been checked.
      File.open(marker, File::WRONLY | File::CREAT | File::EXCL) { |f| f.write("CradleRestoredContent v1\n"); f.flush }
      apply_globals
      log('enabled permanently across both languages')
      true
    end
    def boot
      return unless enabled?
      prepare
      log('enabled; historical resources verified')
    rescue StandardError => e
      # Never start a vanilla session with a save that may require restored IDs.
      log("startup blocked: #{e.class}: #{e.message}")
      msgbox("Restored content is enabled but its files are unavailable or incompatible.\nRepair the restoration bundle before playing.\n#{e.message}")
      SceneManager.exit
      raise
    end
    def patch_map(id, map)
      validate_map(id, map)
      old = read_old(sprintf('Map%03d', id))
      (id == 39 ? [62,93] : [109,272]).each { |e| map.events[e] = translate_event(duplicate(old.events[e])) }
      TILES[id].each { |x,y,z,_now,was| map.data[x,y,z] = was }
      map
    end
    def restored_map(id)
      map = read_old(sprintf('Map%03d', id))
      map.display_name = 'Dream of ■■■' if english? && id == 453
      map.events.each_value { |ev| translate_event(ev) }
      map
    end
    def patch_loaded(filename, data)
      return data unless @prepared && enabled?
      case File.basename(filename.to_s)
      when 'MapInfos.rvdata2'
        @infos.each { |id,info| data[id] = duplicate(info) unless data[id] }
      when /\A(?:BT_)?Items\.rvdata2\z/
        apply_list(data, @items)
      when /\A(?:BT_)?Armors\.rvdata2\z/
        apply_list(data, @armor)
      when /\AMap(\d+)\.rvdata2\z/
        id = $1.to_i
        patch_map(id, data) if TILES.key?(id)
      end
      data
    end
  end
  module LoadHook
    def load_data(filename, *args)
      if CradleRestoredContent.enabled? && File.basename(filename.to_s) =~ /\AMap(450|453)\.rvdata2\z/
        return CradleRestoredContent.restored_map($1.to_i)
      end
      CradleRestoredContent.patch_loaded(filename, super(filename, *args))
    end
    private :load_data
  end
end
CradleRestoredContent.boot
Object.prepend(CradleRestoredContent::LoadHook)
