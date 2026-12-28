// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gtk;
using Adw;
using Gee;
using Imladris.Core;
using Imladris.Services;
using Imladris.AI;

namespace Imladris.UI {

    /**
     * VSCode-style GitHub Account, Publish & Pages/Wiki Dialog.
     * Supports GitHub OAuth Device Flow, Elrond AI Copilot Fusion activation,
     * publishing projects to GitHub, and deploying reports/articles/docs to Pages & Wiki.
     */
    public class GitHubPublishDialog : Adw.PreferencesDialog {
        private string project_dir;
        private string? active_doc_path;
        private string active_doc_text;
        private GitHubService gh_service;
        private CopilotAuthService copilot_auth;
        private Adw.ActionRow account_row;
        private Gtk.Button auth_btn;
        private Adw.ComboRow repo_combo;
        private Gtk.StringList repo_names;
        private Gee.ArrayList<GitHubRepoInfo> repos = new Gee.ArrayList<GitHubRepoInfo> ();
        private Adw.ActionRow status_row;
        private Cancellable? oauth_cancellable = null;

        public GitHubPublishDialog (string project_dir, string? active_doc_path, string active_doc_text) {
            Object (title: "GitHub Publish & Copilot Fusion");
            this.project_dir = project_dir;
            this.active_doc_path = active_doc_path;
            this.active_doc_text = active_doc_text;
            this.gh_service = GitHubService.get_default ();
            this.copilot_auth = CopilotAuthService.get_default ();
            this.closed.connect (() => {
                if (oauth_cancellable != null) {
                    oauth_cancellable.cancel ();
                    oauth_cancellable = null;
                }
            });
            build_pages ();
            refresh_account_ui ();
            if (gh_service.is_authenticated ()) {
                load_repos_async.begin ();
            }
        }

        private void build_pages () {
            var page = new Adw.PreferencesPage () {
                title = "GitHub",
                icon_name = "system-software-install-symbolic"
            };

            // 1. Account & Elrond AI Copilot Fusion
            var auth_group = new Adw.PreferencesGroup () {
                title = "GitHub Account &amp; Elrond AI Copilot Fusion",
                description = "Sign in to GitHub for publishing repositories, Pages, Wikis, and Copilot AI"
            };
            account_row = new Adw.ActionRow () { title = "GitHub Session" };
            auth_btn = new Gtk.Button () { valign = Gtk.Align.CENTER };
            auth_btn.clicked.connect (on_auth_clicked);
            account_row.add_suffix (auth_btn);
            auth_group.add (account_row);

            var fusion_row = new Adw.SwitchRow () {
                title = "Activate in Elrond AI Copilot Fusion",
                subtitle = "Route Elrond AI through your GitHub Copilot subscription for work",
                active = (AiConfigManager.get_default ().active_provider == AiProvider.GITHUB)
            };
            fusion_row.notify["active"].connect (() => {
                GitHubService.activate_copilot_fusion (fusion_row.active);
                this.add_toast (new Adw.Toast (
                    fusion_row.active ? "Elrond AI Copilot Fusion activated" : "Switched Elrond AI back to Sulimo"
                ));
            });
            auth_group.add (fusion_row);
            page.add (auth_group);

            // 2. Publish Project to GitHub (VSCode-style)
            var pub_group = new Adw.PreferencesGroup () {
                title = "Publish Project to GitHub",
                description = "Create a new GitHub repository from this workspace and push"
            };
            string default_name = GLib.Path.get_basename (project_dir);
            var repo_name_row = new Adw.EntryRow () {
                title = "Repository Name",
                text = default_name
            };
            var repo_desc_row = new Adw.EntryRow () {
                title = "Description",
                text = "Scientific report & research project created in Imladris"
            };
            var private_row = new Adw.SwitchRow () {
                title = "Private Repository",
                active = true
            };
            pub_group.add (repo_name_row);
            pub_group.add (repo_desc_row);
            pub_group.add (private_row);

            var publish_btn_row = new Adw.ActionRow () {
                title = "Publish to GitHub",
                subtitle = "Initializes Git if needed, commits changes, and pushes to main"
            };
            var publish_btn = new Gtk.Button.with_label ("Publish Repo") {
                valign = Gtk.Align.CENTER,
                css_classes = { "suggested-action" }
            };
            publish_btn.clicked.connect (() => {
                run_publish_repo.begin (repo_name_row.text.strip (), repo_desc_row.text.strip (), private_row.active);
            });
            publish_btn_row.add_suffix (publish_btn);
            pub_group.add (publish_btn_row);
            page.add (pub_group);

            // 3. Publish Reports / Articles / Docs / Pages / Wiki
            var sites_group = new Adw.PreferencesGroup () {
                title = "Reports, Docs, GitHub Pages &amp; Wiki",
                description = "Deploy your active article, docs/ folder, or Wiki page to an existing GitHub repository"
            };
            repo_names = new Gtk.StringList (null);
            repo_combo = new Adw.ComboRow () {
                title = "Target GitHub Repository",
                model = repo_names
            };
            var refresh_repos_btn = new Gtk.Button.from_icon_name ("view-refresh-symbolic") {
                valign = Gtk.Align.CENTER,
                tooltip_text = "Refresh Repositories"
            };
            refresh_repos_btn.clicked.connect (() => load_repos_async.begin ());
            repo_combo.add_suffix (refresh_repos_btn);
            sites_group.add (repo_combo);

            var pages_row = new Adw.ActionRow () {
                title = "Publish Docs &amp; GitHub Pages",
                subtitle = "Stages active report into docs/ + GitHub Actions workflow and enables Pages"
            };
            var pages_btn = new Gtk.Button.with_label ("Deploy Pages") {
                valign = Gtk.Align.CENTER
            };
            pages_btn.clicked.connect (() => run_publish_pages.begin ());
            pages_row.add_suffix (pages_btn);
            sites_group.add (pages_row);

            string default_wiki_title = "Home";
            if (active_doc_path != null) {
                string b = GLib.Path.get_basename (active_doc_path);
                int dot = b.last_index_of_char ('.');
                default_wiki_title = (dot > 0) ? b.substring (0, dot) : b;
            }
            var wiki_title_row = new Adw.EntryRow () {
                title = "Wiki Page Title",
                text = default_wiki_title
            };
            sites_group.add (wiki_title_row);

            var wiki_row = new Adw.ActionRow () {
                title = "Publish Article to GitHub Wiki",
                subtitle = "Pushes the active document directly to <repo>.wiki.git"
            };
            var wiki_btn = new Gtk.Button.with_label ("Push to Wiki") {
                valign = Gtk.Align.CENTER
            };
            wiki_btn.clicked.connect (() => run_publish_wiki.begin (wiki_title_row.text.strip ()));
            wiki_row.add_suffix (wiki_btn);
            sites_group.add (wiki_row);

            status_row = new Adw.ActionRow () {
                title = "Status",
                subtitle = "Ready"
            };
            sites_group.add (status_row);
            page.add (sites_group);

            this.add (page);
        }

        private void refresh_account_ui () {
            if (copilot_auth.is_signed_in ()) {
                string uname = copilot_auth.get_username ();
                account_row.subtitle = uname.length > 0 ? "Signed in as @" + uname : "Signed in via GitHub OAuth";
                auth_btn.label = "Sign Out";
                auth_btn.remove_css_class ("suggested-action");
            } else if (gh_service.is_authenticated ()) {
                account_row.subtitle = "Authenticated via GitHub PAT";
                auth_btn.label = "OAuth Sign In";
                auth_btn.add_css_class ("suggested-action");
            } else {
                account_row.subtitle = "Not signed in";
                auth_btn.label = "Sign In with GitHub";
                auth_btn.add_css_class ("suggested-action");
            }
        }

        private void on_auth_clicked () {
            if (copilot_auth.is_signed_in ()) {
                copilot_auth.sign_out_async.begin ((o, r) => {
                    copilot_auth.sign_out_async.end (r);
                    refresh_account_ui ();
                });
            } else {
                start_oauth_flow.begin ();
            }
        }

        private async void start_oauth_flow () {
            if (oauth_cancellable != null) return;
            oauth_cancellable = new Cancellable ();
            try {
                var dc = yield copilot_auth.request_device_code_async (oauth_cancellable);
                status_row.subtitle = "Open %s and enter code: %s".printf (dc.verification_uri, dc.user_code);
                AiConfigManager.open_url (dc.verification_uri);
                string tok = yield copilot_auth.poll_device_token_async (dc, oauth_cancellable);
                if (tok.length > 0) {
                    refresh_account_ui ();
                    yield load_repos_async ();
                    this.add_toast (new Adw.Toast ("Signed in to GitHub"));
                }
            } catch (GLib.Error e) {
                status_row.subtitle = "GitHub login failed: " + e.message;
            } finally {
                oauth_cancellable = null;
            }
        }

        private async void load_repos_async () {
            try {
                repos = yield gh_service.list_repos_async ();
                while (repo_names.get_n_items () > 0) repo_names.remove (0);
                foreach (var r in repos) {
                    repo_names.append (r.full_name + (r.is_private ? " (private)" : ""));
                }
            } catch (GLib.Error e) {
                status_row.subtitle = "Repo list: " + e.message;
            }
        }

        private async void run_publish_repo (string name, string desc, bool is_priv) {
            status_row.subtitle = "Publishing repository '%s'…".printf (name);
            try {
                string url = yield gh_service.publish_project_async (project_dir, name, desc, is_priv);
                status_row.subtitle = "Published: " + url;
                yield load_repos_async ();
                this.add_toast (new Adw.Toast ("Published to GitHub!"));
            } catch (GLib.Error e) {
                status_row.subtitle = "Publish failed: " + e.message;
            }
        }

        private async void run_publish_pages () {
            uint idx = repo_combo.selected;
            if (idx >= repos.size) {
                status_row.subtitle = "Select a target GitHub repository first.";
                return;
            }
            var repo = repos[(int) idx];
            status_row.subtitle = "Deploying GitHub Pages to %s…".printf (repo.full_name);
            string? fallback_md = (active_doc_path == null && active_doc_text.length > 0) ? active_doc_text : null;
            try {
                string url = yield gh_service.publish_pages_site_async (project_dir, repo.full_name, active_doc_path, fallback_md);
                status_row.subtitle = "Pages deployed: " + url;
                this.add_toast (new Adw.Toast ("GitHub Pages deployed!"));
            } catch (GLib.Error e) {
                status_row.subtitle = "Pages deploy failed: " + e.message;
            }
        }

        private async void run_publish_wiki (string title) {
            uint idx = repo_combo.selected;
            if (idx >= repos.size) {
                status_row.subtitle = "Select a target GitHub repository first.";
                return;
            }
            var repo = repos[(int) idx];
            status_row.subtitle = "Publishing Wiki page '%s'…".printf (title);
            try {
                string url = yield gh_service.publish_wiki_page_async (repo.full_name, title, active_doc_text);
                status_row.subtitle = "Wiki published: " + url;
                this.add_toast (new Adw.Toast ("Published to GitHub Wiki!"));
            } catch (GLib.Error e) {
                status_row.subtitle = "Wiki publish failed: " + e.message;
            }
        }
    }
}
