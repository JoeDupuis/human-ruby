namespace :graph do
  desc "Authenticate the OneDrive (Microsoft Graph) client via device flow; token is cached for the app"
  task auth: :environment do
    client = HumanRuby::GraphClient.new
    client.authenticate!
    puts "Graph token OK — uploads will work."
  end
end
