json.name "Personal Blog Admin"
json.short_name "Blog Admin"
json.description "Admin for the personal blog's data and reports."

json.icons [
  {src: "/icon-192.png", type: "image/png", sizes: "192x192"},
  {src: "/icon-512.png", type: "image/png", sizes: "512x512"},
  {src: "/icon-maskable-512.png", type: "image/png", sizes: "512x512", purpose: "maskable"}
]

json.start_url "/"
json.display "standalone"
json.scope "/"
json.theme_color "#ffffff"
json.background_color "#f8fafc"

# So the pages opened most are one step from the installed app's icon.
json.shortcuts [
  {name: "Dashboard", url: root_path},
  {name: "Failed syncs", description: "Sync requests that failed", url: sync_requests_path(status: "failed")},
  {name: "Sync health", description: "How each sync has been doing", url: sync_health_report_path},
  {name: "Request report", description: "How the admin's requests have been doing", url: request_report_path},
  {name: "Search insights", description: "What readers search for and find", url: search_insight_report_path},
  {name: "Analytics insights", description: "What Google Analytics shows of readers", url: analytics_insight_report_path},
  {name: "Content report", description: "How each post is doing", url: content_report_path},
  {name: "Countries", description: "Where readers come from", url: country_report_path}
]
