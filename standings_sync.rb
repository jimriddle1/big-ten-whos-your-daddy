#!/usr/bin/env ruby
# frozen_string_literal: true

require 'date'
require 'json'
require 'net/http'
require 'uri'
require 'stringio'
require 'google/apis/sheets_v4'
require 'googleauth'

ESPN_BIG_TEN_GROUP_ID = 7 # Big Ten, men's college basketball

SPREADSHEET_ID = ENV.fetch('SPREADSHEET_ID')
SHEET_NAME = ENV.fetch('SHEET_NAME', 'Standings')
SHEETS_SCOPE = 'https://www.googleapis.com/auth/spreadsheets'
SEASON_MONTHS = [11, 12, 1, 2, 3].freeze

# Runs year-round from an external trigger, so the season restriction lives
# here rather than in that trigger's own schedule.
if !SEASON_MONTHS.include?(Date.today.month) && ENV['FORCE_RUN'] != 'true'
  puts "Outside the Nov-Mar season (today is #{Date.today}) - skipping. Set FORCE_RUN=true to override."
  exit 0
end

# ESPN names a season by the year it ends, e.g. the 2026-27 season is "2027".
def current_season_year(today = Date.today)
  today.month >= 7 ? today.year + 1 : today.year
end

def fetch_standings
  season = current_season_year
  uri = URI(
    "https://site.web.api.espn.com/apis/v2/sports/basketball/mens-college-basketball/standings" \
    "?group=#{ESPN_BIG_TEN_GROUP_ID}&season=#{season}"
  )
  response = Net::HTTP.get_response(uri)
  raise "ESPN API request failed: #{response.code} #{response.message}" unless response.is_a?(Net::HTTPSuccess)

  entries = JSON.parse(response.body).dig('standings', 'entries')
  raise 'Unexpected ESPN API response shape (no standings entries found)' unless entries

  rows = entries.map do |entry|
    stats = entry.fetch('stats', [])
    seed = stats.find { |s| s['type'] == 'playoffseed' }&.fetch('value', nil)
    wins = stats.find { |s| s['type'] == 'vsconf_wins' }&.fetch('value', nil)
    losses = stats.find { |s| s['type'] == 'vsconf_losses' }&.fetch('value', nil)

    {
      seed: seed.to_f,
      team: entry.dig('team', 'location'),
      wins: wins.to_i,
      losses: losses.to_i
    }
  end

  rows.sort_by { |row| row[:seed] }
end

def sheets_service
  creds_io = if ENV['GOOGLE_APPLICATION_CREDENTIALS_JSON']
               StringIO.new(ENV.fetch('GOOGLE_APPLICATION_CREDENTIALS_JSON'))
             else
               File.open(ENV.fetch('GOOGLE_APPLICATION_CREDENTIALS'))
             end

  authorizer = Google::Auth::ServiceAccountCredentials.make_creds(
    json_key_io: creds_io,
    scope: SHEETS_SCOPE
  )
  authorizer.fetch_access_token!

  service = Google::Apis::SheetsV4::SheetsService.new
  service.authorization = authorizer
  service
end

def last_updated_label
  # Fixed EST offset rather than a named timezone: the season runs entirely
  # within EST, so there's no DST to account for (see workflow comments).
  et_now = Time.now.utc - (5 * 3600)
  "#{et_now.strftime('%b %-d, %Y %-I:%M %p')} ET"
end

def write_standings(service, standings)
  header = [['Rank', 'Team', 'Conf Wins', 'Conf Losses', 'Games Played']]
  rows = standings.each_with_index.map do |row, i|
    [i + 1, row[:team], row[:wins], row[:losses], row[:wins] + row[:losses]]
  end

  table_range = Google::Apis::SheetsV4::ValueRange.new(
    range: "#{SHEET_NAME}!A1",
    values: header + rows
  )
  last_updated_range = Google::Apis::SheetsV4::ValueRange.new(
    range: "#{SHEET_NAME}!G1",
    values: [['Last updated', last_updated_label]]
  )

  request = Google::Apis::SheetsV4::BatchUpdateValuesRequest.new(
    value_input_option: 'RAW',
    data: [table_range, last_updated_range]
  )
  service.batch_update_values(SPREADSHEET_ID, request)
end

standings = fetch_standings
raise 'No standings rows parsed from ESPN response' if standings.empty?

service = sheets_service
write_standings(service, standings)

puts "Wrote #{standings.length} Big Ten standings rows to spreadsheet #{SPREADSHEET_ID} (sheet '#{SHEET_NAME}')."
