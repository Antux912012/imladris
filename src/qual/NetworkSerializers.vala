// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Json;

namespace Imladris.Qual {

    /**
     * Lossless Cytoscape Exchange 2.0 (CX2, NDEx-compatible) Serializer & Parser.
     */
    public class Cx2Serializer : GLib.Object {

        public static string serialize (QualGraph g) {
            var b = new Json.Builder ();
            b.begin_array ();

            // 1. Pre-amble CXVersion
            b.begin_object ();
            b.set_member_name ("CXVersion"); b.add_string_value ("2.0");
            b.set_member_name ("hasFragments"); b.add_boolean_value (false);
            b.end_object ();

            // 2. Attribute Declarations
            b.begin_object ();
            b.set_member_name ("attributeDeclarations");
            b.begin_array ();
            b.begin_object ();

            b.set_member_name ("networkAttributes");
            b.begin_object ();
            add_type_decl (b, "name", "string");
            add_type_decl (b, "domain", "string");
            b.end_object ();

            b.set_member_name ("nodes");
            b.begin_object ();
            add_type_decl (b, "name", "string");
            add_type_decl (b, "label", "string");
            add_type_decl (b, "node_type", "string");
            add_type_decl (b, "domain_category", "string");
            add_type_decl (b, "color", "string");
            add_type_decl (b, "groundedness", "integer");
            add_type_decl (b, "density", "integer");
            add_type_decl (b, "sdv_verified", "boolean");
            b.end_object ();

            b.set_member_name ("edges");
            b.begin_object ();
            add_type_decl (b, "interaction", "string");
            add_type_decl (b, "weight", "double");
            add_type_decl (b, "evidence_span_id", "string");
            b.end_object ();

            b.end_object ();
            b.end_array ();
            b.end_object ();

            // 3. Network Attributes
            b.begin_object ();
            b.set_member_name ("networkAttributes");
            b.begin_array ();
            b.begin_object ();
            b.set_member_name ("name"); b.add_string_value (g.name);
            b.set_member_name ("domain"); b.add_string_value (g.domain);
            b.end_object ();
            b.end_array ();
            b.end_object ();

            // 4. Nodes Aspect
            b.begin_object ();
            b.set_member_name ("nodes");
            b.begin_array ();
            foreach (var n in g.nodes) {
                b.begin_object ();
                b.set_member_name ("id"); b.add_int_value (n.int_id);
                b.set_member_name ("x"); b.add_double_value (n.x);
                b.set_member_name ("y"); b.add_double_value (n.y);
                b.set_member_name ("v");
                b.begin_object ();
                b.set_member_name ("name"); b.add_string_value (n.id);
                b.set_member_name ("label"); b.add_string_value (n.label);
                b.set_member_name ("node_type"); b.add_string_value (n.node_type);
                b.set_member_name ("domain_category"); b.add_string_value (n.domain_category);
                b.set_member_name ("color"); b.add_string_value (n.color_hex);
                b.set_member_name ("groundedness"); b.add_int_value (n.groundedness);
                b.set_member_name ("density"); b.add_int_value (n.density);
                b.set_member_name ("sdv_verified"); b.add_boolean_value (n.sdv_verified);
                b.end_object ();
                b.end_object ();
            }
            b.end_array ();
            b.end_object ();

            // 5. Edges Aspect
            b.begin_object ();
            b.set_member_name ("edges");
            b.begin_array ();
            foreach (var e in g.edges) {
                b.begin_object ();
                b.set_member_name ("id"); b.add_int_value (e.int_id);
                b.set_member_name ("s"); b.add_int_value (e.source_int);
                b.set_member_name ("t"); b.add_int_value (e.target_int);
                b.set_member_name ("v");
                b.begin_object ();
                b.set_member_name ("interaction"); b.add_string_value (e.interaction);
                b.set_member_name ("weight"); b.add_double_value (e.weight);
                if (e.evidence_span_id != null && e.evidence_span_id != "") {
                    b.set_member_name ("evidence_span_id");
                    b.add_string_value (e.evidence_span_id);
                }
                b.end_object ();
                b.end_object ();
            }
            b.end_array ();
            b.end_object ();

            // 6. Status Aspect
            b.begin_object ();
            b.set_member_name ("status");
            b.begin_array ();
            b.begin_object ();
            b.set_member_name ("error"); b.add_string_value ("");
            b.set_member_name ("success"); b.add_boolean_value (true);
            b.end_object ();
            b.end_array ();
            b.end_object ();

            b.end_array ();

            var gen = new Json.Generator ();
            gen.pretty = true;
            gen.set_root (b.get_root ());
            return gen.to_data (null);
        }

        private static void add_type_decl (Json.Builder b, string attr_name, string dtype) {
            b.set_member_name (attr_name);
            b.begin_object ();
            b.set_member_name ("d");
            b.add_string_value (dtype);
            b.end_object ();
        }

        private static string safe_json_str (Json.Object o, string key, string fallback) {
            if (o.has_member (key) && !o.get_null_member (key)) {
                return o.get_string_member (key) ?? fallback;
            }
            return fallback;
        }

        public static QualGraph deserialize (string cx2_json) throws GLib.Error {
            var g = new QualGraph ();
            var parser = new Json.Parser ();
            parser.load_from_data (cx2_json, -1);
            var root = parser.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.ARRAY) {
                throw new GLib.IOError.INVALID_DATA ("CX2 root must be a JSON array of aspects.");
            }

            var int_to_str_id = new Gee.HashMap<int, string> ();
            var arr = root.get_array ();

            // Pass 1: networkAttributes and nodes (aspect order in CX2 is not guaranteed)
            for (uint i = 0; i < arr.get_length (); i++) {
                var elem = arr.get_element (i);
                if (elem.get_node_type () != Json.NodeType.OBJECT) continue;
                var obj = elem.get_object ();

                if (obj.has_member ("networkAttributes")) {
                    var na = obj.get_array_member ("networkAttributes");
                    if (na.get_length () > 0) {
                        var n0 = na.get_object_element (0);
                        g.name = safe_json_str (n0, "name", g.name);
                        g.domain = safe_json_str (n0, "domain", g.domain);
                    }
                } else if (obj.has_member ("nodes")) {
                    var narr = obj.get_array_member ("nodes");
                    for (uint j = 0; j < narr.get_length (); j++) {
                        var no = narr.get_object_element (j);
                        int iid = (no.has_member ("id") && !no.get_null_member ("id")) ? (int) no.get_int_member ("id") : (int) (j + 1);
                        double x = (no.has_member ("x") && !no.get_null_member ("x")) ? no.get_double_member ("x") : 0.0;
                        double y = (no.has_member ("y") && !no.get_null_member ("y")) ? no.get_double_member ("y") : 0.0;
                        string nid = @"n-$iid";
                        string lbl = nid;
                        string ntype = "code";
                        string dcat = "general";
                        string col = "#88C0D0";
                        int grnd = 1;
                        int dens = 0;
                        bool sdv = true;
                        if (no.has_member ("v") && !no.get_null_member ("v")) {
                            var v = no.get_object_member ("v");
                            nid = safe_json_str (v, "name", nid);
                            lbl = safe_json_str (v, "label", nid);
                            ntype = safe_json_str (v, "node_type", ntype);
                            dcat = safe_json_str (v, "domain_category", dcat);
                            col = safe_json_str (v, "color", col);
                            if (v.has_member ("groundedness") && !v.get_null_member ("groundedness")) grnd = (int) v.get_int_member ("groundedness");
                            if (v.has_member ("density") && !v.get_null_member ("density")) dens = (int) v.get_int_member ("density");
                            if (v.has_member ("sdv_verified") && !v.get_null_member ("sdv_verified")) sdv = v.get_boolean_member ("sdv_verified");
                        }
                        var node = g.ensure_node (nid, lbl, ntype, col, dcat, grnd);
                        node.int_id = iid;
                        node.x = x;
                        node.y = y;
                        node.groundedness = grnd;
                        node.density = dens;
                        node.sdv_verified = sdv;
                        int_to_str_id.set (iid, nid);
                    }
                }
            }

            // Pass 2: edges
            for (uint i = 0; i < arr.get_length (); i++) {
                var elem = arr.get_element (i);
                if (elem.get_node_type () != Json.NodeType.OBJECT) continue;
                var obj = elem.get_object ();
                if (!obj.has_member ("edges")) continue;
                var earr = obj.get_array_member ("edges");
                for (uint j = 0; j < earr.get_length (); j++) {
                    var eo = earr.get_object_element (j);
                    int s_int = (int) eo.get_int_member ("s");
                    int t_int = (int) eo.get_int_member ("t");
                    string? s_id = int_to_str_id.get (s_int);
                    string? t_id = int_to_str_id.get (t_int);
                    if (s_id == null || t_id == null) continue;
                    string inter = "co_occurs";
                    double w = 1.0;
                    string? sp_id = null;
                    if (eo.has_member ("v") && !eo.get_null_member ("v")) {
                        var v = eo.get_object_member ("v");
                        inter = safe_json_str (v, "interaction", inter);
                        if (v.has_member ("weight") && !v.get_null_member ("weight")) w = v.get_double_member ("weight");
                        if (v.has_member ("evidence_span_id") && !v.get_null_member ("evidence_span_id")) {
                            sp_id = v.get_string_member ("evidence_span_id");
                        }
                    }
                    g.add_or_accumulate_edge (s_id, t_id, inter, w, sp_id);
                }
            }
            return g;
        }
    }

    /**
     * Lossless GraphML (XML) Serializer & Parser for archival and offline exchange.
     */
    public class GraphMlSerializer : GLib.Object {

        public static string serialize (QualGraph g) {
            var sb = new GLib.StringBuilder ();
            sb.append ("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n");
            sb.append ("<graphml xmlns=\"http://graphml.graphdrawing.org/xmlns\">\n");
            sb.append ("  <key id=\"g_domain\" for=\"graph\" attr.name=\"domain\" attr.type=\"string\"/>\n");
            sb.append ("  <key id=\"d_label\" for=\"node\" attr.name=\"label\" attr.type=\"string\"/>\n");
            sb.append ("  <key id=\"d_type\" for=\"node\" attr.name=\"node_type\" attr.type=\"string\"/>\n");
            sb.append ("  <key id=\"d_domain\" for=\"node\" attr.name=\"domain_category\" attr.type=\"string\"/>\n");
            sb.append ("  <key id=\"d_color\" for=\"node\" attr.name=\"color\" attr.type=\"string\"/>\n");
            sb.append ("  <key id=\"d_grounded\" for=\"node\" attr.name=\"groundedness\" attr.type=\"int\"/>\n");
            sb.append ("  <key id=\"d_density\" for=\"node\" attr.name=\"density\" attr.type=\"int\"/>\n");
            sb.append ("  <key id=\"d_sdv\" for=\"node\" attr.name=\"sdv_verified\" attr.type=\"boolean\"/>\n");
            sb.append ("  <key id=\"d_x\" for=\"node\" attr.name=\"x\" attr.type=\"double\"/>\n");
            sb.append ("  <key id=\"d_y\" for=\"node\" attr.name=\"y\" attr.type=\"double\"/>\n");
            sb.append ("  <key id=\"e_inter\" for=\"edge\" attr.name=\"interaction\" attr.type=\"string\"/>\n");
            sb.append ("  <key id=\"e_weight\" for=\"edge\" attr.name=\"weight\" attr.type=\"double\"/>\n");
            sb.append ("  <key id=\"e_span\" for=\"edge\" attr.name=\"evidence_span_id\" attr.type=\"string\"/>\n");
            sb.append_printf ("  <graph id=\"%s\" edgedefault=\"directed\">\n", GLib.Markup.escape_text (g.name));
            sb.append_printf ("    <data key=\"g_domain\">%s</data>\n", GLib.Markup.escape_text (g.domain));

            foreach (var n in g.nodes) {
                sb.append_printf ("    <node id=\"%s\">\n", GLib.Markup.escape_text (n.id));
                sb.append_printf ("      <data key=\"d_label\">%s</data>\n", GLib.Markup.escape_text (n.label));
                sb.append_printf ("      <data key=\"d_type\">%s</data>\n", GLib.Markup.escape_text (n.node_type));
                sb.append_printf ("      <data key=\"d_domain\">%s</data>\n", GLib.Markup.escape_text (n.domain_category));
                sb.append_printf ("      <data key=\"d_color\">%s</data>\n", GLib.Markup.escape_text (n.color_hex));
                sb.append_printf ("      <data key=\"d_grounded\">%d</data>\n", n.groundedness);
                sb.append_printf ("      <data key=\"d_density\">%d</data>\n", n.density);
                sb.append_printf ("      <data key=\"d_sdv\">%s</data>\n", n.sdv_verified ? "true" : "false");
                sb.append_printf ("      <data key=\"d_x\">%.4f</data>\n", n.x);
                sb.append_printf ("      <data key=\"d_y\">%.4f</data>\n", n.y);
                sb.append ("    </node>\n");
            }

            foreach (var e in g.edges) {
                sb.append_printf (
                    "    <edge id=\"%s\" source=\"%s\" target=\"%s\">\n",
                    GLib.Markup.escape_text (e.id),
                    GLib.Markup.escape_text (e.source_id),
                    GLib.Markup.escape_text (e.target_id)
                );
                sb.append_printf ("      <data key=\"e_inter\">%s</data>\n", GLib.Markup.escape_text (e.interaction));
                sb.append_printf ("      <data key=\"e_weight\">%.4f</data>\n", e.weight);
                if (e.evidence_span_id != null && e.evidence_span_id != "") {
                    sb.append_printf ("      <data key=\"e_span\">%s</data>\n", GLib.Markup.escape_text (e.evidence_span_id));
                }
                sb.append ("    </edge>\n");
            }

            sb.append ("  </graph>\n</graphml>\n");
            return sb.str;
        }

        private class GraphMlParseState {
            public QualGraph graph;
            public bool seen_root = false;
            public QualGraphNode? current_node = null;
            public QualGraphEdge? current_edge = null;
            public string? current_data_key = null;
            public GLib.StringBuilder data_buf = new GLib.StringBuilder ();

            public GraphMlParseState (QualGraph g) {
                this.graph = g;
            }

            private static string? get_attr (string[] attr_names, string[] attr_values, string target) {
                for (int i = 0; i < attr_names.length && i < attr_values.length; i++) {
                    if (attr_names[i] == target) {
                        return attr_values[i];
                    }
                }
                return null;
            }

            public void on_start_element (
                GLib.MarkupParseContext context,
                string element_name,
                string[] attribute_names,
                string[] attribute_values
            ) throws GLib.MarkupError {
                if (element_name == "graphml") {
                    seen_root = true;
                } else if (element_name == "graph") {
                    string? gid = get_attr (attribute_names, attribute_values, "id");
                    if (gid != null && gid.length > 0) {
                        graph.name = gid;
                    }
                } else if (element_name == "node") {
                    string? nid = get_attr (attribute_names, attribute_values, "id");
                    if (nid != null && nid.length > 0) {
                        current_node = graph.ensure_node (nid, nid, "code");
                    } else {
                        current_node = null;
                    }
                } else if (element_name == "edge") {
                    string? eid = get_attr (attribute_names, attribute_values, "id");
                    string? src = get_attr (attribute_names, attribute_values, "source");
                    string? dst = get_attr (attribute_names, attribute_values, "target");
                    if (src != null && src.length > 0 && dst != null && dst.length > 0) {
                        var sn = graph.ensure_node (src, src, "code");
                        var tn = graph.ensure_node (dst, dst, "code");
                        current_edge = new QualGraphEdge () {
                            int_id = graph.edges.size + 1,
                            id = (eid != null && eid.length > 0) ? eid : @"e-$(graph.edges.size + 1)",
                            source_int = sn.int_id,
                            target_int = tn.int_id,
                            source_id = src,
                            target_id = dst
                        };
                        graph.edges.add (current_edge);
                    } else {
                        current_edge = null;
                    }
                } else if (element_name == "data") {
                    current_data_key = get_attr (attribute_names, attribute_values, "key");
                    data_buf.truncate (0);
                }
            }

            public void on_end_element (
                GLib.MarkupParseContext context,
                string element_name
            ) throws GLib.MarkupError {
                if (element_name == "data") {
                    if (current_data_key != null) {
                        string val = data_buf.str.strip ();
                        if (current_node != null) {
                            switch (current_data_key) {
                                case "d_label": current_node.label = val; break;
                                case "d_type": current_node.node_type = val; break;
                                case "d_domain": current_node.domain_category = val; break;
                                case "d_color": current_node.color_hex = val; break;
                                case "d_grounded": current_node.groundedness = int.parse (val); break;
                                case "d_density": current_node.density = int.parse (val); break;
                                case "d_sdv": current_node.sdv_verified = (val == "true" || val == "1"); break;
                                case "d_x": current_node.x = double.parse (val); break;
                                case "d_y": current_node.y = double.parse (val); break;
                            }
                        } else if (current_edge != null) {
                            switch (current_data_key) {
                                case "e_inter": current_edge.interaction = val; break;
                                case "e_weight": current_edge.weight = double.parse (val); break;
                                case "e_span": current_edge.evidence_span_id = val != "" ? val : null; break;
                            }
                        } else if (current_data_key == "g_domain") {
                            graph.domain = val;
                        }
                    }
                    current_data_key = null;
                    data_buf.truncate (0);
                } else if (element_name == "node") {
                    current_node = null;
                } else if (element_name == "edge") {
                    current_edge = null;
                }
            }

            public void on_text (
                GLib.MarkupParseContext context,
                string text,
                size_t text_len
            ) throws GLib.MarkupError {
                if (current_data_key != null && text_len > 0) {
                    data_buf.append_len (text, (ssize_t) text_len);
                }
            }
        }

        private static void markup_start_cb (
            GLib.MarkupParseContext context,
            string element_name,
            string[] attribute_names,
            string[] attribute_values
        ) throws GLib.MarkupError {
            var state = (GraphMlParseState) context.get_user_data ();
            state.on_start_element (context, element_name, attribute_names, attribute_values);
        }

        private static void markup_end_cb (
            GLib.MarkupParseContext context,
            string element_name
        ) throws GLib.MarkupError {
            var state = (GraphMlParseState) context.get_user_data ();
            state.on_end_element (context, element_name);
        }

        private static void markup_text_cb (
            GLib.MarkupParseContext context,
            string text,
            size_t text_len
        ) throws GLib.MarkupError {
            var state = (GraphMlParseState) context.get_user_data ();
            state.on_text (context, text, text_len);
        }

        public static QualGraph deserialize (string xml_text) throws GLib.Error {
            var g = new QualGraph ();
            var state = new GraphMlParseState (g);
            GLib.MarkupParser parser = {
                markup_start_cb,
                markup_end_cb,
                markup_text_cb,
                null,
                null
            };
            var ctx = new GLib.MarkupParseContext (parser, (GLib.MarkupParseFlags) 0, state, null);
            ctx.parse (xml_text, xml_text.length);
            ctx.end_parse ();

            if (!state.seen_root) {
                throw new GLib.IOError.INVALID_DATA ("Invalid GraphML document: missing <graphml> root.");
            }
            return g;
        }
    }
}
