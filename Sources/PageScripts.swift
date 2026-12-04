import UIKit

/// 注入網頁的 JavaScript：點擊、填寫文字、下拉選單、捲動。
enum PageScripts {

    /// 在游標位置模擬點擊。回傳 JSON：一般點擊、文字欄位或下拉選單。
    static func click(x: CGFloat, y: CGFloat, width: CGFloat) -> String {
        """
        (function(){
          var s = window.innerWidth / \(width);
          var x = \(x) * s, y = \(y) * s;
          window.open = function(u){ if (u) { location.href = u; } return null; };
          var el = document.elementFromPoint(x, y);
          if (!el) return '';
          var a = el.closest ? el.closest('a') : null;
          if (a && a.target && a.target !== '_self') a.target = '_self';
          var opts = {bubbles:true, cancelable:true, view:window, clientX:x, clientY:y, button:0};
          ['pointerdown','mousedown','pointerup','mouseup'].forEach(function(t){
            try {
              var ev = (t.indexOf('pointer') === 0 && window.PointerEvent) ? new PointerEvent(t, opts) : new MouseEvent(t, opts);
              el.dispatchEvent(ev);
            } catch(e) {}
          });
          var old = document.querySelectorAll('[data-tvb-focus]');
          for (var i = 0; i < old.length; i++) old[i].removeAttribute('data-tvb-focus');
          var tag = el.tagName;
          if (tag === 'SELECT') {
            el.setAttribute('data-tvb-focus', '1');
            return JSON.stringify({type:'select', index:el.selectedIndex,
              options:Array.prototype.map.call(el.options, function(o){ return o.text; })});
          }
          var textTypes = /^(text|search|email|url|tel|password|number|)$/i;
          var editable = el.isContentEditable ? el
            : (el.closest ? el.closest('[contenteditable=""],[contenteditable="true"]') : null);
          if (tag === 'TEXTAREA' || (tag === 'INPUT' && textTypes.test(el.getAttribute('type') || '')) || editable) {
            var target = editable || el;
            target.setAttribute('data-tvb-focus', '1');
            target.focus();
            return JSON.stringify({type:'text',
              value: editable ? target.innerText : target.value,
              placeholder: target.getAttribute('placeholder') || target.getAttribute('aria-label') || '',
              password: target.type === 'password'});
          }
          if (typeof el.click === 'function') { el.click(); }
          else { el.dispatchEvent(new MouseEvent('click', opts)); }
          return JSON.stringify({type:'click'});
        })();
        """
    }

    /// 把文字填入剛剛點到的欄位；submit 為 true 時模擬按 Enter / 送出表單。
    static func setText(_ value: String, submit: Bool) -> String {
        """
        (function(){
          var el = document.querySelector('[data-tvb-focus]');
          if (!el) return;
          var v = \(jsString(value));
          if (el.isContentEditable) {
            el.focus(); el.innerText = v;
          } else {
            var proto = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
            var d = Object.getOwnPropertyDescriptor(proto, 'value');
            if (d && d.set) { d.set.call(el, v); } else { el.value = v; }
          }
          el.dispatchEvent(new Event('input', {bubbles:true}));
          el.dispatchEvent(new Event('change', {bubbles:true}));
          if (\(submit)) {
            var k = {key:'Enter', code:'Enter', keyCode:13, which:13, bubbles:true, cancelable:true};
            var notCancelled = el.dispatchEvent(new KeyboardEvent('keydown', k));
            el.dispatchEvent(new KeyboardEvent('keypress', k));
            el.dispatchEvent(new KeyboardEvent('keyup', k));
            if (notCancelled && el.form) {
              if (el.form.requestSubmit) { el.form.requestSubmit(); } else { el.form.submit(); }
            }
          }
        })();
        """
    }

    static func selectOption(_ index: Int) -> String {
        """
        (function(){
          var el = document.querySelector('[data-tvb-focus]');
          if (!el) return;
          el.selectedIndex = \(index);
          el.dispatchEvent(new Event('input', {bubbles:true}));
          el.dispatchEvent(new Event('change', {bubbles:true}));
        })();
        """
    }

    /// 原生捲不動時（網站用內層 div 捲動），改捲游標下方可捲動的元素。
    static func scroll(atX x: CGFloat, y: CGFloat, dx: CGFloat, dy: CGFloat,
                       width: CGFloat, smooth: Bool) -> String {
        """
        (function(){
          var s = window.innerWidth / \(width);
          var x = \(x) * s, y = \(y) * s, dx = \(dx) * s, dy = \(dy) * s;
          var behavior = '\(smooth ? "smooth" : "auto")';
          var el = document.elementFromPoint(x, y);
          while (el && el !== document.body && el !== document.documentElement) {
            var cs = getComputedStyle(el);
            var canY = dy !== 0 && /(auto|scroll|overlay)/.test(cs.overflowY) && el.scrollHeight > el.clientHeight;
            var canX = dx !== 0 && /(auto|scroll|overlay)/.test(cs.overflowX) && el.scrollWidth > el.clientWidth;
            if (canY || canX) { el.scrollBy({left:dx, top:dy, behavior:behavior}); return; }
            el = el.parentElement;
          }
          window.scrollBy({left:dx, top:dy, behavior:behavior});
        })();
        """
    }

    /// 把 Swift 字串安全地轉成 JavaScript 字串常值。
    private static func jsString(_ s: String) -> String {
        guard let data = try? JSONEncoder().encode(s),
              let text = String(data: data, encoding: .utf8) else { return "\"\"" }
        return text
    }
}
