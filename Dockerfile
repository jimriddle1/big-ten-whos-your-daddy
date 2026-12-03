FROM ruby:3.3-slim

WORKDIR /app

COPY Gemfile Gemfile.lock* ./
RUN bundle install

COPY standings_sync.rb ./

CMD ["ruby", "standings_sync.rb"]
