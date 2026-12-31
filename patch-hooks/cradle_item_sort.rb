# encoding: UTF-8
# SPDX-License-Identifier: GPL-2.0-only
# Inventory presentation only. Native category/slot eligibility and default
# ordering are computed first; recency is a bounded, per-save numeric history.
module CradleItemSort
  KEY = :TAB
  FOOTER_HEIGHT = 24

  def self.kind(item)
    case item
    when RPG::Item   then :item
    when RPG::Weapon then :weapon
    when RPG::Armor  then :armor
    end
  end

  def self.recent?
    $game_party && $game_party.cradle_item_sort_recent?
  end

  def self.order(entries)
    return entries unless recent? && entries.is_a?(Array)
    history = $game_party.cradle_item_sort_history
    # A zero score means unknown. Tie-break with original position, including
    # all items predating this feature. Keep the unequip (nil) option at the end.
    entries.each_with_index.sort_by do |item, index|
      type = kind(item)
      group = type && history[type]
      score = group.is_a?(Hash) ? group[item.id] : nil
      [item.nil? ? 1 : 0, score.is_a?(Integer) && score > 0 ? -score : 0, index]
    end.map { |item, index| item }
  end

  def self.strip_missing_mods(party, missing)
    return false unless party
    history = party.instance_variable_get(:@cradle_item_sort_history)
    return false unless history.is_a?(Hash) && history[:armor].is_a?(Hash)
    old_size = history[:armor].size
    history[:armor].delete_if { |id, _| missing.call(id) }
    old_size != history[:armor].size
  end

  def self.label
    if File.basename(Dir.pwd).downcase == 'zh_cn'
      recent? ? 'Tab  排序：最近获得' : 'Tab  排序：默认'
    else
      recent? ? 'Tab  Sort: Recently acquired' : 'Tab  Sort: Default'
    end
  end

  module PartyHook
    def cradle_item_sort_history
      @cradle_item_sort_history.is_a?(Hash) ? @cradle_item_sort_history : {}
    end

    def cradle_item_sort_recent?
      @cradle_item_sort_mode == :recent
    end

    def cradle_item_sort_toggle
      @cradle_item_sort_mode = cradle_item_sort_recent? ? :default : :recent
    end

    def gain_item(item, amount, *args)
      # The original game already accepts an optional fourth "new" argument;
      # equipment trades pass false. Observe actual gains, not attempted gains
      # at the inventory cap or losses. Storage withdrawals are suppressed below.
      type = CradleItemSort.kind(item)
      track = type && amount.is_a?(Numeric) && amount > 0 &&
              args[1] != false && !@cradle_item_sort_storage_transfer
      before = item_number(item) if track
      result = super
      if track && item_number(item) > before
        @cradle_item_sort_history = cradle_item_sort_history
        group = @cradle_item_sort_history[type]
        group = @cradle_item_sort_history[type] = {} unless group.is_a?(Hash)
        @cradle_item_sort_serial = @cradle_item_sort_serial.to_i + 1
        group[item.id] = @cradle_item_sort_serial
      end
      result
    end

    def cradle_item_sort_without_tracking
      previous = @cradle_item_sort_storage_transfer
      @cradle_item_sort_storage_transfer = true
      yield
    ensure
      if previous
        @cradle_item_sort_storage_transfer = previous
      elsif instance_variable_defined?(:@cradle_item_sort_storage_transfer)
        remove_instance_variable(:@cradle_item_sort_storage_transfer)
      end
    end
  end

  module StorehouseHook
    def do_out(*args)
      $game_party.cradle_item_sort_without_tracking { super }
    end
  end

  module ListHook
    def cradle_item_sort_enable
      @cradle_item_sort_enabled = true
    end

    def make_item_list
      result = super
      @data = CradleItemSort.order(@data) if @cradle_item_sort_enabled
      result
    end
  end

  module MenuHook
    def start
      result = super
      window = @item_window
      return result unless window && !window.disposed?
      window.cradle_item_sort_enable
      # Give the indicator its own space, not an overlay over a usable row.
      # A very small custom window still receives sorting, without losing rows.
      if window.height >= window.item_height * 2 + FOOTER_HEIGHT
        window.height -= FOOTER_HEIGHT
        @cradle_item_sort_footer = Sprite.new(@viewport)
        sprite = @cradle_item_sort_footer
        sprite.bitmap = Bitmap.new(window.width, FOOTER_HEIGHT)
        sprite.x = window.x
        sprite.y = window.y + window.height
        sprite.z = window.z + 2
        cradle_item_sort_draw_footer
      end
      window.refresh
      result
    end

    def cradle_item_sort_draw_footer
      sprite = @cradle_item_sort_footer
      return unless sprite && !sprite.disposed?
      bitmap = sprite.bitmap
      bitmap.fill_rect(0, 0, bitmap.width, bitmap.height, Color.new(23, 23, 27, 255))
      bitmap.fill_rect(0, 0, bitmap.width, 1, Color.new(113, 104, 85))
      bitmap.font.name = Font.default_name
      bitmap.font.size = 17
      bitmap.font.bold = false
      bitmap.font.italic = false
      bitmap.font.outline = false
      bitmap.font.shadow = false
      bitmap.font.color = Color.new(224, 217, 198)
      bitmap.draw_text(12, 0, bitmap.width - 24, bitmap.height, CradleItemSort.label, 2)
    end

    def update
      result = super
      # Only these two scenes own this action. Do not toggle during item use's
      # actor-selection modal, nor during Alt+Tab application switching.
      if SceneManager.scene.equal?(self) && $game_party && !Input.press?(:ALT) && Input.triggerex?(KEY) &&
          [@item_window, @category_window, @command_window, @slot_window].any? { |w|
            w && !w.disposed? && w.active && w.visible && w.open?
          }
        $game_party.cradle_item_sort_toggle
        if @item_window && !@item_window.disposed?
          old_index = @item_window.index
          @item_window.refresh
          @item_window.top_row = 0
          @item_window.select(@item_window.item_max > 0 && old_index >= 0 ? 0 : -1)
        end
        cradle_item_sort_draw_footer
        Sound.play_cursor
      end
      result
    end

    def terminate
      super
    ensure
      sprite = @cradle_item_sort_footer
      if sprite && !sprite.disposed?
        sprite.bitmap.dispose if sprite.bitmap && !sprite.bitmap.disposed?
        sprite.dispose
      end
      @cradle_item_sort_footer = nil
    end
  end

  def self.install
    Game_Party.prepend(PartyHook)
    Scene_Storehouse.prepend(StorehouseHook) if defined?(Scene_Storehouse)
    Window_ItemList.prepend(ListHook)
    Scene_Item.prepend(MenuHook)
    Scene_Equip.prepend(MenuHook)
  end
end
CradleItemSort.install
