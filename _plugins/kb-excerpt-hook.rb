#!/usr/bin/env ruby
#
# kb: 검색엔진 · 링크 미리보기 설명(meta description) = 글 머리 표 건너뛴 본문 첫 문단.
# 기본 excerpt 는 첫 문단 = 글 머리 표(`{: .post-meta }`) 라서 "구분 내용 📅 시점 …" 이 들어감.
# description 을 직접 쓴 글은 건드리지 않음.

# :post_init 은 본문을 읽기 전이라 :pre_render(본문 읽음 · 변환 전 마크다운)에서 함
Jekyll::Hooks.register :posts, :pre_render do |post|
  next if post.data['description']

  paragraphs = post.content.to_s.split(/\n\s*\n/)
  text = paragraphs.find do |block|
    s = block.strip
    !s.empty? &&
      !s.start_with?('|', '{:', '#', '```', '<', '>', '!', '-', '*') &&
      s !~ /\A\d+\.\s/
  end
  next unless text

  plain = text
    .gsub(/`([^`]*)`/, '\1')
    .gsub(/\[([^\]]*)\]\([^)]*\)/, '\1')
    .gsub(/[*_]{1,2}([^*_]+)[*_]{1,2}/, '\1')
    .gsub(/\s+/, ' ')
    .strip

  post.data['excerpt'] = plain.length > 160 ? plain[0, 157] + '...' : plain
end
