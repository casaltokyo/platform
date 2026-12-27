# In development everything is on and answered by fakes. On the server the board switches each part on.
Part.list.each(&:switch_on) if Rails.env.local?
