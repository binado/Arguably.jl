import { fileURLToPath } from 'node:url'
import footnote from 'markdown-it-footnote'
import { tabsMarkdownPlugin } from 'vitepress-plugin-tabs'
import { defineConfig } from 'vitepress'
import { juliaReplTransformer } from './julia-repl-transformer'
import { mathjaxPlugin } from './mathjax-plugin'

const mathjax = mathjaxPlugin()

export default defineConfig({
  // DocumenterVitepress fills in the base, output directory, and navigation.
  base: 'REPLACE_ME_DOCUMENTER_VITEPRESS',
  outDir: 'REPLACE_ME_DOCUMENTER_VITEPRESS',
  title: 'Arguably.jl',
  cleanUrls: false,
  markdown: {
    codeTransformers: [juliaReplTransformer()],
    config(md) {
      md.use(tabsMarkdownPlugin)
      md.use(footnote)
      mathjax.markdownConfig(md)
    },
  },
  vite: {
    plugins: [mathjax.vitePlugin],
    optimizeDeps: {
      exclude: ['@nolebase/vitepress-plugin-enhanced-readabilities/client', 'vitepress', '@nolebase/ui'],
    },
    ssr: {
      noExternal: ['@nolebase/vitepress-plugin-enhanced-readabilities', '@nolebase/ui'],
    },
    define: {
      __DEPLOY_ABSPATH__: JSON.stringify('REPLACE_ME_DOCUMENTER_VITEPRESS_DEPLOY_ABSPATH'),
    },
    resolve: {
      alias: {
        '@': fileURLToPath(new URL('../components', import.meta.url)),
      },
    },
  },
  themeConfig: {
    nav: 'REPLACE_ME_DOCUMENTER_VITEPRESS',
    sidebar: 'REPLACE_ME_DOCUMENTER_VITEPRESS',
    sidebarDrawer: 'REPLACE_ME_DOCUMENTER_VITEPRESS_SIDEBAR_DRAWER',
    editLink: 'REPLACE_ME_DOCUMENTER_VITEPRESS',
    search: { provider: 'local' },
    socialLinks: [
      { icon: 'github', link: 'REPLACE_ME_DOCUMENTER_VITEPRESS' },
    ],
  },
})
