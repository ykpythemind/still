# Pin npm packages by running ./bin/importmap

pin "application"
pin "@hotwired/turbo-rails", to: "turbo.min.js"
pin "@hotwired/stimulus", to: "stimulus.min.js"
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
pin_all_from "app/javascript/controllers", under: "controllers"
pin "@rails/actioncable", to: "actioncable.esm.js"
pin_all_from "app/javascript/channels", under: "channels"
# xterm.js terminal renderer, vendored into vendor/javascript (see README "Setup").
# Pinned only when present so the app still boots before the one-time vendoring step.
if Rails.root.join("vendor/javascript/xterm.js").exist?
  pin "@xterm/xterm", to: "xterm.js"
  pin "@xterm/addon-fit", to: "addon-fit.js"
end
