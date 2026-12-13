# Turning on Google Tasks

Underlay needs two things beyond the Google Calendar setup: the Google Tasks API switched on in your Google Cloud
project, and your permission for Tasks.

1. Open <https://console.cloud.google.com/apis/library/tasks.googleapis.com>, check that the project named at the top is
   the one you made for Underlay, and click **Enable**.
2. Open **Google Auth Platform → Data Access → Add or remove scopes**. Find **Google Tasks API** with the scope
   `https://www.googleapis.com/auth/tasks`, tick it, then click **Update** and **Save**. (Scopes are listed only for APIs
   that are enabled, so do step 1 first. If it is missing, paste the scope under "Manually add scopes".)
3. In Underlay, click the calendar icon in the menu bar, choose **Calendars…**, then **Turn On Google Tasks…**. Your
   browser opens. Choose the same Google account. If Google shows checkboxes, leave both Calendar and Tasks ticked.

Tasks appear in the week as soon as the browser says you can return to Underlay. A change in step 1 can take a few
minutes to reach Google's servers; Underlay checks again every minute.
