# encoding: UTF-8
# SPDX-License-Identifier: GPL-2.0-only
# Replace only the outdated right-hand title footer. No game artwork is distributed
# or permanently modified; the small overlay is owned by the title scene.
module CradleTitleControls
  X = 301
  Y = 433
  WIDTH = 366
  HEIGHT = 25
  def self.lines(locale)
    if locale == 'zh_cn'
      ['F1 按键与设置  /  F8 静音  /  Alt+Enter 全屏']
    else
      ['F1 Controls & Settings  /  F8 Mute  /  Alt+Enter Fullscreen']
    end
  end
  def self.build(locale)
    bitmap = Bitmap.new(WIDTH, HEIGHT)
    bitmap.fill_rect(0, 0, WIDTH, HEIGHT, Color.new(25, 25, 25))
    bitmap.font.size = 16
    bitmap.font.bold = false
    bitmap.font.italic = false
    bitmap.font.outline = false if bitmap.font.respond_to?(:outline=)
    bitmap.font.shadow = false if bitmap.font.respond_to?(:shadow=)
    bitmap.font.color = Color.new(206, 206, 206)
    text = lines(locale)
    while bitmap.font.size > 10 && text.any? { |line| bitmap.text_size(line).width > WIDTH - 16 }
      bitmap.font.size -= 1
    end
    bitmap.draw_text(3, 0, WIDTH - 15, HEIGHT, text[0], 2)
    bitmap
  end
  module TitleHook
    def start
      result = super
      if Graphics.width == 667 && Graphics.height == 487 && @marquee_window
        @cradle_title_controls = Sprite.new
        locale = File.basename(Dir.pwd).downcase == 'zh_cn' ? 'zh_cn' : 'en_us'
        @cradle_title_controls.bitmap = CradleTitleControls.build(locale)
        @cradle_title_controls.x = CradleTitleControls::X
        @cradle_title_controls.y = CradleTitleControls::Y
        @cradle_title_controls.z = 180
      end
      result
    end
    def terminate
      super
    ensure
      if @cradle_title_controls
        @cradle_title_controls.bitmap.dispose if @cradle_title_controls.bitmap && !@cradle_title_controls.bitmap.disposed?
        @cradle_title_controls.dispose unless @cradle_title_controls.disposed?
        @cradle_title_controls = nil
      end
    end
  end
end
Scene_Title.prepend(CradleTitleControls::TitleHook)
