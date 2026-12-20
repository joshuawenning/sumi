# Sumi

Sumi is a flat-file site framework for Ruby. A site is a directory. Sumi reads it and renders HTML.

A page is a folder. The folder's place in the tree is its URL, a leading number such as `1_` is only sort order, and the Markdown file's name selects the template. `about.md` uses `about.html.erb`, and `about.yml` describes the fields in that file. A missing template falls back to `default.html.erb`. Files that are not Markdown stay beside the page and are served from that page's URL.

There is no database and no account system.

## Run the example

Ruby 3.2 or newer.

```sh
cd example
bundle install
bundle exec rackup --host 127.0.0.1 --port 9292
```

Open <http://127.0.0.1:9292>.

## Site layout

```
content/
  site.md
  home/
    home.md
  1_notes/
    notes.md
    _drafts/
      another-leaf/
        note.md
    a-leaf/
      note.md
site/
  blueprints/
    default.yml
    note.yml
    site.yml
  templates/
    default.html.erb
    note.html.erb
assets/
  site.css
config.ru
```

`content/site.md` holds fields for the whole site, such as the title. It is not a page. `home` is the page at `/`, and the other folders in `content/` are its children. `error` is rendered for an unknown URL and is not linked in the tree.

A content file is YAML front matter and a Markdown body:

```markdown
---
title: A leaf
---

The prose.
```

A blueprint has the same name as the template. It describes the fields the content file holds, and it does not store the content. `about.md` shares `site/blueprints/about.yml`:

```yaml
fields:
  title:
    type: text
body:
  type: markdown
```

`title` is the front matter field. The Markdown after the front matter is `body`. `site/blueprints/site.yml` describes `content/site.md`, which holds the site title and no prose. A content file with no blueprint of its own, such as `garden.md`, uses `default.yml`. `home.yml` and `note.yml` describe those templates the same way.

In a template, `page.title` is the field, `page.text` is the body rendered to HTML, and `page.children` are the child pages. `<%= %>` is escaped. Print the rendered body with `<%== page.text %>`. Other front-matter fields are available the same way, as `page.intro` or `page["intro"]`.

Images stay beside the page, the same as any other file. `page.images` is those image files, in filename order. `page.image` is the cover: the file named by the `image` field, or the first image if that field is empty. `page.gallery` is the cover, then the rest. An image has `url`, `alt`, `width`, and `height`. Alt text comes from `alts`, a mapping of filename to text, or from `alt` when the file is the cover. A blueprint field of type `image` is a choice of the files beside that page.

```erb
<% page.gallery.each do |image| %>
  <img alt="<%= image.alt %>" height="<%= image.height %>" src="<%= image.url %>" width="<%= image.width %>">
<% end %>
```

`config.ru` mounts the site:

```ruby
require "sumi"

run Sumi::Application.new(root: __dir__)
```

Sumi keeps the loaded site in memory and rebuilds it when a content or blueprint file changes, so editing a file and refreshing is the loop.

## Panel

Open `/panel` to edit the site. The panel writes the same files a text editor writes: YAML front matter and a Markdown body, shaped by the blueprint with the template's name. It is not a second store. There is no account system.

A draft is that same folder, kept in `_drafts` beside its parent. It has no public URL. Publishing moves the folder into the public tree, and an optional number sets its order. Unpublishing moves it back into `_drafts` and drops the number. A page inside an unpublished folder stays off the site until that parent is published. Listed and unlisted pages are still a number prefix on the folder.

An editor can:

- see the pages in folder order, with drafts listed under their parent
- change a page's fields and body, then save that file
- change the fields in `content/site.md`
- add a page, as a draft or a published page, which creates a folder and a content file named for its template
- give a published folder a number to set its order, without putting the number in the address
- publish a draft, or unpublish a page
- remove a page, which deletes that folder

`/panel/pages/about` edits `content/2_about/about.md`. `/panel/pages/notes/drafts/another-leaf` edits the draft under Notes. `/panel/site` edits the site file. A page with no blueprint of its own, such as the garden, uses `default.yml`.

## Tests

From the repository root:

```sh
bundle install
bundle exec rake test
```
