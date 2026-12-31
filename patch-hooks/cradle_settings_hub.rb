# encoding: UTF-8
# SPDX-License-Identifier: GPL-2.0-only
module CradleSettingsHub
  @open = false
  class << self
    def open?; @open; end
    def f1?; Input.trigger?(:F1) || (Input.respond_to?(:triggerex?) && Input.triggerex?(:F1)); end
    def title?; SceneManager.scene_is?(Scene_Title); end
    def t(en, zh); File.basename(Dir.pwd).downcase == 'zh_cn' ? zh : en; end
    def open
      return if @open
      @open = true
      menu = Menu.new(title?)
      native = menu.run
    rescue StandardError => e
      CradleDiagnostic.log("settings hub: #{e.class}: #{e.message}") if defined?(CradleDiagnostic)
    ensure
      menu.dispose if menu
      @open = false
      System.show_settings if native && defined?(System) && System.respond_to?(:show_settings)
    end
  end
  class Menu
    def initialize(title)
      @title = title
      @w = [Graphics.width - 32, 544].min
      @h = [Graphics.height - 32, 405].min
      @bitmap = Bitmap.new(@w,@h)
      @sprite = Sprite.new
      @sprite.bitmap = @bitmap
      @sprite.x = (Graphics.width - @w)/2
      @sprite.y = (Graphics.height - @h)/2
      @sprite.z = 99995
      @state = :main
      @selected = 0
      @closed = false
      @native = false
      @message = nil
    end
    def t(en,zh); CradleSettingsHub.t(en,zh); end
    def dark; Color.new(18,20,25,252); end
    def white; Color.new(225,225,225); end
    def gold; Color.new(224,195,139); end
    def muted; Color.new(151,151,155); end
    def text(x,y,w,h,str,size=18,color=white,align=0)
      @bitmap.font.size=size
      @bitmap.font.color=color
      @bitmap.font.bold=false
      @bitmap.draw_text(x,y,w,h,str,align)
    end
    def guide
      [['Alt+Enter',t('Toggle fullscreen','切换全屏')],
       ['F1',t('Controls & settings','按键与设置')],
       ['F2',t('Toggle FPS counter','切换帧率显示')],
       ['F6',t('Favourite / unfavourite skills','收藏 / 取消收藏技能')],
       ['F7',t('Save transfer (title only)','存档传输（仅标题）')],
       ['F8',t('Mute / unmute game audio','游戏静音 / 取消静音')],
       ['F9',t('Return to title','返回标题')],
       ['Tab',t('Item / equipment sorting','物品 / 装备排序')]]
    end
    def options
      case @state
      when :main
        options = [[t('Engine settings','引擎设置'),:native]]
        if @title
          label = if CradleRestoredContent.enabled?
            t('Restored content  —  ENABLED','恢复内容  —  已启用')
          elsif !CradleRestoredContent.ready?
            t('Restored content  —  files missing','恢复内容  —  文件缺失')
          else
            t('Enable restored content','启用恢复内容')
          end
          options << [label, :restore]
        end
        options << [t('Back','返回'),:close]
        options
      when :confirm
        [[t('Cancel','取消'),:back],[t('Confirm permanent activation','确认永久启用'),:activate]]
      else
        [[t('Back','返回'),:back]]
      end
    end
    def draw
      @bitmap.clear
      @bitmap.fill_rect(0,0,@w,@h,dark)
      @bitmap.fill_rect(0,0,@w,2,gold)
      text(20,10,@w-40,30,t('CONTROLS & SETTINGS','按键与设置'),24,gold)
      @bitmap.fill_rect(20,46,@w-40,1,Color.new(77,70,59))
      if @state == :main
        guide.each_with_index do |(key,desc),i|
          y=55+i*24
          text(25,y,112,24,key,17,gold)
          text(143,y,@w-163,24,desc,17)
        end
        y0=255
      elsif @state == :confirm
        text(20,65,@w-40,30,t('Restore removed quests & outfits?','恢复被移除的任务和服装？'),20,gold)
        lines = [t('Adds Red Trial and the two removed rooms.','添加 Red Trial 服装及两个已删除的房间。'),
                 t('This is a permanent, one-time opt-in.','这是一次性的永久启用操作。'),
                 t('No option to turn it off after confirmation.','确认后将无法关闭此功能。'),
                 t('Applies to both languages and all patched saves.','适用于两种语言和所有补丁存档。'),
                 t('Leave restored rooms before exporting saves.','导出存档前请离开恢复的房间。')]
        lines.each_with_index { |line,i| text(20,106+i*25,@w-40,24,line,16) }
        y0=255
      else
        text(20,74,@w-40,28,@message || '',18,gold)
        y0=255
      end
      options.each_with_index do |(label,_),i|
        y=y0+i*34
        @bitmap.fill_rect(20,y,@w-40,30,Color.new(68,62,50)) if i==@selected
        text(32,y,@w-64,30,label,18,i==@selected ? gold : white)
      end
      text(20,@h-32,@w-40,24,t('↑ ↓  Select     Enter  Confirm     Esc  Back','↑ ↓  选择     回车  确认     Esc  返回'),14,muted,1)
    end
    def run
      # Eat the opening F1 so holding it cannot immediately close this menu.
      draw
      until @closed
        Graphics.update
        Input.update
        if Input.trigger?(:B) || CradleSettingsHub.f1?
          @state == :main ? @closed=true : back
        elsif Input.repeat?(:DOWN)
          @selected=(@selected+1)%options.size
          draw
        elsif Input.repeat?(:UP)
          @selected=(@selected-1)%options.size
          draw
        elsif Input.trigger?(:C)
          choose(options[@selected][1])
        end
      end
      @native
    end
    def back; @state=:main; @selected=0; draw; end
    def result(message); @state=:result; @selected=0; @message=message; draw; end
    def choose(action)
      case action
      when :native; @native=true; @closed=true
      when :close; @closed=true
      when :back; back
      when :restore
        if CradleRestoredContent.enabled?
          result(t('Restored content is permanently enabled.','恢复内容已永久启用。'))
        elsif !CradleRestoredContent.ready?
          result(t('Repair the restoration files first.','请先修复恢复内容的文件。'))
        else
          @state=:confirm; @selected=0; draw
        end
      when :activate
        raise 'Title screen only' unless @title
        CradleRestoredContent.activate!
        result(t('Restored content enabled. Enjoy!','恢复内容已启用。祝您游戏愉快！'))
      end
    rescue StandardError => e
      CradleDiagnostic.log("restoration refused: #{e.class}: #{e.message}") if defined?(CradleDiagnostic)
      result(t('Activation failed. See the diagnostic log.','启用失败。请查看诊断日志。'))
    end
    def dispose
      @sprite.dispose if @sprite && !@sprite.disposed?
      @bitmap.dispose if @bitmap && !@bitmap.disposed?
    end
  end
  module InputHook
    def update(*args)
      result=super
      if CradleSettingsHub.f1? && !CradleSettingsHub.open? &&
        !(defined?(CradleSaveTransfer) && CradleSaveTransfer.instance_variable_get(:@open))
        CradleSettingsHub.open
      end
      result
    end
  end
end
Input.singleton_class.prepend(CradleSettingsHub::InputHook)
